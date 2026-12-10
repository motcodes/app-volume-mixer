import Foundation

public struct ChannelSetting: Codable, Equatable, Sendable {
    public var volume: Float = 1
    public var muted = false

    public init(volume: Float = 1, muted: Bool = false) {
        self.volume = volume
        self.muted = muted
    }

    public var isDefault: Bool { volume == 1 && !muted }

    /// Linear gain this setting applies.
    public var effectiveGain: Float { muted ? 0 : ChannelGain.gain(forSlider: volume) }
}

/// Per-app and master settings, persisted to UserDefaults on every set.
public final class SettingsStore: @unchecked Sendable {
    private static let channelsKey = "channelSettings"
    private static let masterKey = "masterSetting"

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var channels: [String: ChannelSetting]
    private var master: ChannelSetting

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let decoder = JSONDecoder()
        channels = defaults.data(forKey: Self.channelsKey)
            .flatMap { try? decoder.decode([String: ChannelSetting].self, from: $0) } ?? [:]
        master = defaults.data(forKey: Self.masterKey)
            .flatMap { try? decoder.decode(ChannelSetting.self, from: $0) } ?? ChannelSetting()
    }

    public func channel(_ bundleID: String) -> ChannelSetting {
        lock.withLock { channels[bundleID] ?? ChannelSetting() }
    }

    /// Default values remove the entry, so "adjusted" means "has an entry".
    public func setChannel(_ bundleID: String, _ s: ChannelSetting) {
        let data: Data? = lock.withLock {
            channels[bundleID] = s.isDefault ? nil : s
            return try? JSONEncoder().encode(channels)
        }
        defaults.set(data, forKey: Self.channelsKey)
    }

    public func isAdjusted(_ bundleID: String) -> Bool {
        lock.withLock { channels[bundleID] != nil }
    }

    public var masterSetting: ChannelSetting {
        get { lock.withLock { master } }
        set {
            lock.withLock { master = newValue }
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.masterKey)
        }
    }
}
