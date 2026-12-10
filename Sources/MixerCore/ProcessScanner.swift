import AppKit
import UniformTypeIdentifiers
import CoreAudio
import Foundation

public enum ProcessScanner {
    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t

    private static let responsibleFn: ResponsibleFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else {
            return nil
        }
        return unsafeBitCast(sym, to: ResponsibleFn.self)
    }()

    public static func responsiblePID(for pid: pid_t) -> pid_t {
        guard let fn = responsibleFn else { return pid }
        return fn(pid)
    }

    public static func scan() -> [AudioProcessRecord] {
        let objects: [AudioObjectID] = HAL.readArray(AudioObjectID(kAudioObjectSystemObject),
                                                     kAudioHardwarePropertyProcessObjectList)
        return objects.compactMap { obj in
            guard let pid: pid_t = HAL.read(obj, kAudioProcessPropertyPID), pid > 0 else { return nil }
            let running: UInt32 = HAL.read(obj, kAudioProcessPropertyIsRunningOutput) ?? 0
            return AudioProcessRecord(objectID: obj, pid: pid,
                                      bundleID: HAL.readString(obj, kAudioProcessPropertyBundleID),
                                      isRunningOutput: running != 0,
                                      responsiblePID: responsiblePID(for: pid))
        }
    }

    /// Reads bundle ID, name, and activation policy for a running process.
    public static func appInfo(_ pid: pid_t) -> AppInfo? {
        guard let app = NSRunningApplication(processIdentifier: pid),
              let bundleID = app.bundleIdentifier else { return nil }
        return AppInfo(bundleID: bundleID, name: app.localizedName ?? bundleID,
                       isRegularApp: app.activationPolicy == .regular)
    }

    /// First-run pinned list: Spotify, Apple Music, and every installed browser (apps that open both https
    /// links and HTML files; https alone also matches apps like terminals that register the scheme).
    /// Only installed apps are included.
    public static func defaultPinnedApps() -> [PinnedApp] {
        func ids(_ urls: [URL]) -> Set<String> { Set(urls.compactMap { Bundle(url: $0)?.bundleIdentifier }) }
        let workspace = NSWorkspace.shared
        let browsers = ids(workspace.urlsForApplications(toOpen: URL(string: "https://www.apple.com")!))
            .intersection(ids(workspace.urlsForApplications(toOpen: .html)))
        return browsers.union(["com.spotify.client", "com.apple.Music"])
            .compactMap { id in appName(bundleID: id).map { PinnedApp(bundleID: id, name: $0) } }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Display name of an installed app, or nil if it isn't installed.
    public static func appName(bundleID: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return appName(at: url)
    }

    /// Display name of the app bundle at `url`, without the ".app" extension.
    public static func appName(at url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// Running regular apps whose bundle ID is in `bundleIDs`, one per bundle ID (the first instance wins,
    /// e.g. when Playwright runs several copies of a browser).
    public static func runningApps(in bundleIDs: Set<String>) -> [RunningApp] {
        var seen: Set<String> = []
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, !app.isTerminated,
                  let id = app.bundleIdentifier, bundleIDs.contains(id), seen.insert(id).inserted else { return nil }
            return RunningApp(bundleID: id, name: app.localizedName ?? id, pid: app.processIdentifier)
        }
    }
}

public struct RunningApp: Equatable, Sendable {
    public var bundleID: String
    public var name: String
    public var pid: pid_t
}
