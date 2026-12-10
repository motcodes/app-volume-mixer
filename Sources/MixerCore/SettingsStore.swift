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

/// An app the user wants in the mixer whenever it's running, even silent. Disabled entries stay in the
/// settings list but aren't pinned.
public struct PinnedApp: Codable, Equatable, Identifiable, Sendable {
    public var bundleID: String
    public var name: String
    public var isEnabled: Bool

    public var id: String { bundleID }

    public init(bundleID: String, name: String, isEnabled: Bool = true) {
        self.bundleID = bundleID
        self.name = name
        self.isEnabled = isEnabled
    }
}

/// Per-app and master settings plus the pinned-app list, persisted to UserDefaults on every set.
public final class SettingsStore: @unchecked Sendable {
    private static let channelsKey = "channelSettings"
    private static let masterKey = "masterSetting"
    private static let pinnedKey = "pinnedApps"

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var channels: [String: ChannelSetting]
    private var master: ChannelSetting
    private var pinned: [PinnedApp]?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let decoder = JSONDecoder()
        channels = defaults.data(forKey: Self.channelsKey)
            .flatMap { try? decoder.decode([String: ChannelSetting].self, from: $0) } ?? [:]
        master = defaults.data(forKey: Self.masterKey)
            .flatMap { try? decoder.decode(ChannelSetting.self, from: $0) } ?? ChannelSetting()
        pinned = defaults.data(forKey: Self.pinnedKey)
            .flatMap { try? decoder.decode([PinnedApp].self, from: $0) }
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

    /// The pinned-app list, or nil if it has never been set (so the caller can seed defaults once).
    public var pinnedApps: [PinnedApp]? {
        get { lock.withLock { pinned } }
        set {
            lock.withLock { pinned = newValue }
            defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.pinnedKey)
        }
    }
}
