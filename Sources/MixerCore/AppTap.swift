import AudioToolbox
import CoreAudio
import Foundation
import os

public enum TapError: Error, CustomStringConvertible {
    case status(String, OSStatus)
    case unsupportedFormat(String)

    public var description: String {
        switch self {
        case let .status(step, status): return "\(step) failed (\(status))"
        case let .unsupportedFormat(desc): return "unsupported tap format: \(desc)"
        }
    }
}

/// IO-thread-only state for one tap.
private final class RenderBox {
    var current: Float
    init(current: Float) { self.current = current }
}

/// One process tap + private aggregate + IOProc for one app. Engine-queue only.
final class AppTap {
    private static let log = Logger(subsystem: "com.matt.AppVolumeMixer", category: "tap")

    let bundleID: String
    let processObjectIDs: [AudioObjectID]
    let outputUID: String

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var started = false

    init(group: AppGroup, outputUID: String, gain: ChannelGain, master: ChannelGain) throws {
        bundleID = group.bundleID
        processObjectIDs = group.processObjectIDs
        self.outputUID = outputUID

        do {
            try create(gain: gain, master: master)
            Self.log.info("tap created for \(group.bundleID, privacy: .public) on \(outputUID, privacy: .public)")
        } catch {
            Self.log.error("tap failed for \(group.bundleID, privacy: .public): \(String(describing: error), privacy: .public)")
            stop()
            throw error
        }
    }

    private func create(gain: ChannelGain, master: ChannelGain) throws {
        // 1. Tap description. mutedWhenTapped: if we stall or die, macOS unmutes the app.
        let desc = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        desc.uuid = UUID()
        desc.name = "AppVolumeMixer-\(bundleID)"
        desc.isPrivate = true
        desc.muteBehavior = .mutedWhenTapped

        // 2. Process tap.
        var tap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(desc, &tap)
        guard status == noErr else { throw TapError.status("CreateProcessTap", status) }
        tapID = tap

        // Stereo mixdown; the format confirms the channel count the renderer must read.
        var tapChannels = 2
        if let fmt: AudioStreamBasicDescription = HAL.read(tapID, kAudioTapPropertyFormat) {
            let isFloat32 = fmt.mFormatID == kAudioFormatLinearPCM
                && fmt.mFormatFlags & kAudioFormatFlagIsFloat != 0
                && fmt.mBitsPerChannel == 32
            let summary = "rate=\(fmt.mSampleRate) ch=\(fmt.mChannelsPerFrame) bits=\(fmt.mBitsPerChannel) flags=\(fmt.mFormatFlags)"
            Self.log.info("tap format for \(self.bundleID, privacy: .public): \(summary, privacy: .public)")
            guard isFloat32, fmt.mChannelsPerFrame > 0 else { throw TapError.unsupportedFormat(summary) }
            tapChannels = Int(fmt.mChannelsPerFrame)
        }

        // 3. Private aggregate: real output device + our tap.
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "AppVolumeMixer-\(bundleID)",
            kAudioAggregateDeviceUIDKey: HAL.aggregateUIDPrefix + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: desc.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        var agg = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &agg)
        guard status == noErr else { throw TapError.status("CreateAggregateDevice", status) }
        aggID = agg

        // 4. IOProc. Start at the current target so a muted app never blasts on rebuild.
        let box = RenderBox(current: gain.targetValue() * master.targetValue())
        var proc: AudioDeviceIOProcID?
        // The aggregate lists the output device's own input streams (e.g. a headset mic) before
        // the tap, so the renderer reads the tap from the last `tapChannels` input channels.
        status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggID, nil) { [tapChannels] _, inInput, _, outOutput, _ in
            Renderer.render(input: inInput, output: outOutput, tapChannels: tapChannels,
                            targetGain: gain.targetValue() * master.targetValue(),
                            currentGain: &box.current)
        }
        guard status == noErr, let proc else { throw TapError.status("CreateIOProcID", status) }
        procID = proc

        // Turn off every input stream except the tap's (the last one), so a device mic is never opened.
        // Order verified with a probe aggregate (built-in speakers + mic + tap): mic stream first, tap last.
        let inputStreams: [AudioObjectID] = HAL.readArray(aggID, kAudioDevicePropertyStreams,
                                                          scope: kAudioObjectPropertyScopeInput)
        let inputChannels = HAL.channelCount(aggID, scope: kAudioObjectPropertyScopeInput)
        if inputStreams.count > 1 {
            let last = inputStreams.count - 1
            let usage = HAL.setInputStreamUsage(aggID, ioProc: proc) { $0 == last }
            if usage != noErr {
                Self.log.error("IOProcStreamUsage failed (\(usage)) for \(self.bundleID, privacy: .public)")
            }
        }
        Self.log.info("aggregate input for \(self.bundleID, privacy: .public): streams=\(inputStreams.count) channels=\(inputChannels) tapChannels=\(tapChannels)")

        // 5. Start.
        status = AudioDeviceStart(aggID, proc)
        guard status == noErr else { throw TapError.status("DeviceStart", status) }
        started = true
    }

    /// Idempotent. Order: stop → destroy IOProc → destroy aggregate → destroy tap.
    func stop() {
        let hadAnything = tapID != kAudioObjectUnknown
        if started, let procID {
            AudioDeviceStop(aggID, procID)
            started = false
        }
        if let procID {
            AudioDeviceDestroyIOProcID(aggID, procID)
            self.procID = nil
        }
        if aggID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggID)
            aggID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        if hadAnything {
            Self.log.info("tap stopped for \(self.bundleID, privacy: .public)")
        }
    }

    deinit { stop() }
}
