import CoreAudio
import Foundation

public struct OutputDevice: Hashable, Identifiable, Sendable {
    public let id: AudioObjectID
    public let uid: String
    public let name: String
    /// `kAudioDevicePropertyTransportType` (built-in, Bluetooth, AirPlay, …).
    public let transportType: UInt32

    public init(id: AudioObjectID, uid: String, name: String, transportType: UInt32 = 0) {
        self.id = id
        self.uid = uid
        self.name = name
        self.transportType = transportType
    }
}

/// The single place raw Core Audio property access lives.
public enum HAL {
    public final class ListenerToken {
        fileprivate let object: AudioObjectID
        fileprivate var address: AudioObjectPropertyAddress
        fileprivate let queue: DispatchQueue?
        fileprivate let block: AudioObjectPropertyListenerBlock

        fileprivate init(object: AudioObjectID, address: AudioObjectPropertyAddress,
                         queue: DispatchQueue?, block: @escaping AudioObjectPropertyListenerBlock) {
            self.object = object
            self.address = address
            self.queue = queue
            self.block = block
        }
    }

    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    public static func read<T>(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var addr = address(selector, scope: scope)
        var size = UInt32(MemoryLayout<T>.size)
        let ptr = UnsafeMutableRawPointer.allocate(byteCount: MemoryLayout<T>.size, alignment: MemoryLayout<T>.alignment)
        defer { ptr.deallocate() }
        let status = AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, ptr)
        guard status == noErr, size == UInt32(MemoryLayout<T>.size) else { return nil }
        return ptr.load(as: T.self)
    }

    public static func readArray<T>(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [T] {
        var addr = address(selector, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(obj, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<T>.stride
        guard count > 0 else { return [] }
        let ptr = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<T>.alignment)
        defer { ptr.deallocate() }
        guard AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, ptr) == noErr else { return [] }
        let actual = Int(size) / MemoryLayout<T>.stride
        let typed = ptr.bindMemory(to: T.self, capacity: actual)
        return Array(UnsafeBufferPointer(start: typed, count: actual))
    }

    public static func readString(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                  scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> String? {
        var addr = address(selector, scope: scope)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, $0)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    @discardableResult
    public static func write<T>(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: T,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> OSStatus {
        var addr = address(selector, scope: scope)
        var v = value
        return withUnsafePointer(to: &v) {
            AudioObjectSetPropertyData(obj, &addr, 0, nil, UInt32(MemoryLayout<T>.size), $0)
        }
    }

    public static func addListener(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                   queue: DispatchQueue?,
                                   _ block: @escaping AudioObjectPropertyListenerBlock) -> ListenerToken? {
        var addr = address(selector)
        guard AudioObjectAddPropertyListenerBlock(obj, &addr, queue, block) == noErr else { return nil }
        return ListenerToken(object: obj, address: addr, queue: queue, block: block)
    }

    public static func removeListener(_ token: ListenerToken) {
        AudioObjectRemovePropertyListenerBlock(token.object, &token.address, token.queue, token.block)
    }

    public static func defaultOutputDevice() -> AudioObjectID? {
        guard let id: AudioObjectID = read(AudioObjectID(kAudioObjectSystemObject),
                                           kAudioHardwarePropertyDefaultOutputDevice),
              id != kAudioObjectUnknown else { return nil }
        return id
    }

    public static func deviceUID(_ id: AudioObjectID) -> String? {
        readString(id, kAudioDevicePropertyDeviceUID)
    }

    public static func deviceName(_ id: AudioObjectID) -> String? {
        readString(id, kAudioObjectPropertyName)
    }

    /// UID prefix of the private aggregates AppTap creates; never offered as an output.
    public static let aggregateUIDPrefix = "com.matt.AppVolumeMixer.agg."

    public static func outputDevices() -> [OutputDevice] {
        let ids: [AudioObjectID] = readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices)
        return ids.compactMap { id in
            let streams: [AudioObjectID] = readArray(id, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
            guard !streams.isEmpty, let uid = deviceUID(id), !uid.hasPrefix(aggregateUIDPrefix) else { return nil }
            return OutputDevice(id: id, uid: uid, name: deviceName(id) ?? uid,
                                transportType: read(id, kAudioDevicePropertyTransportType) ?? 0)
        }
    }

    /// Total channels in a device's stream configuration for `scope`.
    public static func channelCount(_ id: AudioObjectID, scope: AudioObjectPropertyScope) -> Int {
        var addr = address(kAudioDevicePropertyStreamConfiguration, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    /// Enables only the input streams (by index) for which `isOn` returns true, for one IOProc.
    public static func setInputStreamUsage(_ device: AudioObjectID, ioProc: AudioDeviceIOProcID,
                                           isOn: (Int) -> Bool) -> OSStatus {
        var addr = address(kAudioDevicePropertyIOProcStreamUsage, scope: kAudioObjectPropertyScopeInput)
        let streams: [AudioObjectID] = readArray(device, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
        // Layout of AudioHardwareIOProcStreamUsage: mIOProc, mNumberStreams, mStreamIsOn[n].
        let flagsOffset = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!
        let byteCount = flagsOffset + streams.count * MemoryLayout<UInt32>.stride
        let raw = UnsafeMutableRawPointer.allocate(byteCount: byteCount,
                                                   alignment: MemoryLayout<AudioHardwareIOProcStreamUsage>.alignment)
        defer { raw.deallocate() }
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
        let usage = raw.assumingMemoryBound(to: AudioHardwareIOProcStreamUsage.self)
        usage.pointee.mIOProc = unsafeBitCast(ioProc, to: UnsafeMutableRawPointer.self)
        usage.pointee.mNumberStreams = UInt32(streams.count)
        var size = UInt32(byteCount)
        var status = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, raw)
        guard status == noErr else { return status }
        let flags = (raw + flagsOffset).assumingMemoryBound(to: UInt32.self)
        for i in 0..<streams.count { flags[i] = isOn(i) ? 1 : 0 }
        status = AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(byteCount), raw)
        return status
    }

    @discardableResult
    public static func setDefaultOutputDevice(_ id: AudioObjectID) -> OSStatus {
        write(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, id)
    }
}
