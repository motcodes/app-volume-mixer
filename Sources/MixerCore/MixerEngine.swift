import CoreAudio
import Foundation
import os

/// Owns every tap. All mutable state lives on `queue`; `onUpdate` fires on main.
public final class MixerEngine: @unchecked Sendable {
    public struct Channel: Identifiable, Equatable {
        public let id: String // bundle ID
        public let name: String
        public let appPID: pid_t
        public let setting: ChannelSetting
        public let isPlaying: Bool
    }

    public enum Status: Equatable, Sendable { case needsPermission, denied, running, noOutputDevice }

    /// A pinned app with its volume setting, for the settings list.
    public struct PinnedEntry: Identifiable, Equatable {
        public let app: PinnedApp
        public let setting: ChannelSetting
        public var id: String { app.bundleID }
    }

    public struct Snapshot: Equatable {
        public var status: Status
        public var channels: [Channel]
        public var outputDevices: [OutputDevice]
        public var defaultOutputUID: String?
        public var master: ChannelSetting
        public var pinned: [PinnedEntry]

        public static let initial = Snapshot(status: .running, channels: [], outputDevices: [],
                                             defaultOutputUID: nil, master: ChannelSetting(), pinned: [])
    }

    /// Invoked on main, only when the snapshot changed.
    public var onUpdate: ((Snapshot) -> Void)?

    private static let log = Logger(subsystem: "com.matt.AppVolumeMixer", category: "engine")
    private static let lingerInterval: TimeInterval = 4
    private static let retryInterval: TimeInterval = 5
    private static let permissionFailureLimit = 3

    private let queue = DispatchQueue(label: "com.matt.AppVolumeMixer.engine", qos: .userInitiated)
    private let settings: SettingsStore
    private let ownPID = getpid()

    private var status: Status = .running
    private var taps: [String: AppTap] = [:]
    private var gains: [String: ChannelGain] = [:]
    private let master = ChannelGain()
    private var lastActive: [String: Date] = [:]
    private var failedAt: [String: Date] = [:]
    /// Apps whose tap creation failed in a way that looks like a permission problem, since the last success.
    private var permissionFailures: Set<String> = []
    private var outputUID: String?
    private var pollTimer: DispatchSourceTimer?
    private var defaultOutputListener: HAL.ListenerToken?
    private var pendingRebuild: DispatchWorkItem?
    private var activity: NSObjectProtocol?
    private var lastSent: Snapshot?
    private var lastDesired: [AppGroup] = []
    /// Running pinned apps, refreshed every reconcile.
    private var lastPinned: [RunningApp] = []

    public init(settings: SettingsStore) {
        self.settings = settings
    }

    // MARK: Lifecycle

    public func start() {
        queue.async {
            if self.settings.pinnedApps == nil { self.settings.pinnedApps = ProcessScanner.defaultPinnedApps() }
            self.startOnQueue()
        }
    }

    public func requestPermission() {
        AudioCapturePermission.request { granted in
            self.queue.async {
                if granted {
                    self.startOnQueue()
                } else {
                    self.status = .denied
                    self.publish(groups: [])
                }
            }
        }
    }

    public func stopSync() {
        queue.sync {
            pollTimer?.cancel()
            pollTimer = nil
            if let token = defaultOutputListener { HAL.removeListener(token) }
            defaultOutputListener = nil
            pendingRebuild?.cancel()
            stopAllTaps()
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
        }
    }

    private func startOnQueue() {
        guard pollTimer == nil else { return }
        switch AudioCapturePermission.preflight() {
        case .unknown:
            status = .needsPermission
            publish(groups: [])
            return
        case .denied:
            status = .denied
            publish(groups: [])
            return
        case .authorized:
            break
        }
        status = .running
        master.setTarget(settings.masterSetting.effectiveGain)
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical],
                                                         reason: "Per-app audio mixing")
        outputUID = HAL.defaultOutputDevice().flatMap(HAL.deviceUID)

        defaultOutputListener = HAL.addListener(AudioObjectID(kAudioObjectSystemObject),
                                                kAudioHardwarePropertyDefaultOutputDevice,
                                                queue: queue) { [weak self] _, _ in
            self?.scheduleOutputRebuild()
        }

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.5, leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in self?.reconcile() }
        timer.resume()
        pollTimer = timer
    }

    // MARK: Reconcile

    private func reconcile() {
        guard status == .running || status == .noOutputDevice else { return }
        if outputUID == nil { outputUID = HAL.defaultOutputDevice().flatMap(HAL.deviceUID) }
        guard let outputUID else {
            stopAllTaps()
            status = .noOutputDevice
            publish(groups: [])
            return
        }
        status = .running

        let now = Date()
        let groups = GroupResolver.resolve(ProcessScanner.scan(), ownPID: ownPID,
                                           excludedBundleIDs: GroupResolver.defaultExcluded,
                                           appInfo: ProcessScanner.appInfo)
        var desired: [AppGroup] = []
        for group in groups {
            let id = group.bundleID
            if group.isRunningOutput { lastActive[id] = now }
            let lingering = taps[id] != nil
                && lastActive[id].map { now.timeIntervalSince($0) < Self.lingerInterval } == true
            if group.isRunningOutput || settings.isAdjusted(id) || lingering {
                desired.append(group)
            }
        }

        let desiredIDs = Set(desired.map(\.bundleID))
        for (id, tap) in taps where !desiredIDs.contains(id) {
            tap.stop()
            taps[id] = nil
        }

        for group in desired {
            let id = group.bundleID
            if let tap = taps[id] {
                if tap.processObjectIDs == group.processObjectIDs && tap.outputUID == outputUID { continue }
                tap.stop()
                taps[id] = nil
            }
            if let failed = failedAt[id], now.timeIntervalSince(failed) < Self.retryInterval { continue }

            let gain = gains[id] ?? ChannelGain()
            gains[id] = gain
            gain.setTarget(settings.channel(id).effectiveGain)
            master.setTarget(settings.masterSetting.effectiveGain)
            do {
                taps[id] = try AppTap(group: group, outputUID: outputUID, gain: gain, master: master)
                failedAt[id] = nil
                permissionFailures.removeAll()
            } catch {
                failedAt[id] = now
                if case let TapError.status(step, _) = error, step == "CreateProcessTap" || step == "DeviceStart" {
                    permissionFailures.insert(id)
                }
                if permissionFailures.count >= Self.permissionFailureLimit {
                    Self.log.error("repeated tap failures; treating audio capture as denied")
                    pollTimer?.cancel()
                    pollTimer = nil
                    stopAllTaps()
                    status = .denied
                    publish(groups: [])
                    return
                }
            }
        }

        lastDesired = desired
        let pinnedIDs = Set((settings.pinnedApps ?? []).filter(\.isEnabled).map(\.bundleID))
        lastPinned = ProcessScanner.runningApps(in: pinnedIDs).filter { $0.pid != ownPID }
        publish(groups: desired, pinned: lastPinned)
    }

    private func stopAllTaps() {
        for tap in taps.values { tap.stop() }
        taps.removeAll()
    }

    private func scheduleOutputRebuild() {
        pendingRebuild?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.rebuildForNewOutput() }
        pendingRebuild = work
        queue.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func rebuildForNewOutput() {
        let uid = HAL.defaultOutputDevice().flatMap(HAL.deviceUID)
        guard uid != outputUID else { return }
        Self.log.info("default output changed to \(uid ?? "none", privacy: .public)")
        outputUID = uid
        stopAllTaps()
        reconcile()
    }

    /// Rows: apps with a live tap, plus always-listed running apps that have none yet (shown as not playing;
    /// their setting applies as soon as they get a tap).
    private func publish(groups: [AppGroup], pinned: [RunningApp] = []) {
        var channels = groups.compactMap { group -> Channel? in
            guard taps[group.bundleID] != nil else { return nil }
            return Channel(id: group.bundleID, name: group.name, appPID: group.appPID,
                           setting: settings.channel(group.bundleID), isPlaying: group.isRunningOutput)
        }
        let listed = Set(channels.map(\.id))
        for app in pinned where !listed.contains(app.bundleID) {
            channels.append(Channel(id: app.bundleID, name: app.name, appPID: app.pid,
                                    setting: settings.channel(app.bundleID), isPlaying: false))
        }
        channels.sort {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        let pinnedEntries = (settings.pinnedApps ?? []).map {
            PinnedEntry(app: $0, setting: settings.channel($0.bundleID))
        }
        let snapshot = Snapshot(status: status, channels: channels,
                                outputDevices: status == .running ? HAL.outputDevices() : [],
                                defaultOutputUID: outputUID, master: settings.masterSetting,
                                pinned: pinnedEntries)
        guard snapshot != lastSent else { return }
        lastSent = snapshot
        DispatchQueue.main.async { [weak self] in self?.onUpdate?(snapshot) }
    }

    // MARK: UI entry points

    public func setChannel(bundleID: String, setting: ChannelSetting) {
        queue.async {
            self.settings.setChannel(bundleID, setting)
            self.gains[bundleID]?.setTarget(setting.effectiveGain)
            self.publish(groups: self.lastDesired, pinned: self.lastPinned)
        }
    }

    public func setMaster(_ setting: ChannelSetting) {
        queue.async {
            self.settings.masterSetting = setting
            self.master.setTarget(setting.effectiveGain)
            self.publish(groups: self.lastDesired, pinned: self.lastPinned)
        }
    }

    /// Adds an app to the pinned list (enabled); no-op if it's already there.
    public func addPinnedApp(bundleID: String, name: String) {
        updatePinnedApps { apps in
            guard !apps.contains(where: { $0.bundleID == bundleID }) else { return }
            apps.append(PinnedApp(bundleID: bundleID, name: name))
        }
    }

    public func removePinnedApp(bundleID: String) {
        updatePinnedApps { $0.removeAll { $0.bundleID == bundleID } }
    }

    public func setPinnedApp(bundleID: String, enabled: Bool) {
        updatePinnedApps { apps in
            for i in apps.indices where apps[i].bundleID == bundleID { apps[i].isEnabled = enabled }
        }
    }

    /// Applies `change` to the stored list on the engine queue, so back-to-back edits (a multi-app add,
    /// quick toggles) each see the previous one's result rather than a stale snapshot.
    private func updatePinnedApps(_ change: @escaping (inout [PinnedApp]) -> Void) {
        queue.async {
            var apps = self.settings.pinnedApps ?? []
            change(&apps)
            self.settings.pinnedApps = apps
            let enabled = Set(apps.filter(\.isEnabled).map(\.bundleID))
            self.lastPinned = self.lastPinned.filter { enabled.contains($0.bundleID) }
            self.publish(groups: self.lastDesired, pinned: self.lastPinned)
        }
    }

    public func setOutputDevice(_ id: AudioObjectID) {
        queue.async {
            let status = HAL.setDefaultOutputDevice(id)
            if status != noErr { Self.log.error("set default output failed (\(status))") }
        }
    }
}
