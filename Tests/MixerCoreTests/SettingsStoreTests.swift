import Foundation
import Testing
@testable import MixerCore

@Suite struct SettingsStoreTests {
    private let suite = UUID().uuidString

    @Test func settingsSurviveANewStore() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults)
        store.setChannel("com.spotify.client", ChannelSetting(volume: 0.2, muted: false))
        store.masterSetting = ChannelSetting(volume: 0.5, muted: true)

        let reloaded = SettingsStore(defaults: try #require(UserDefaults(suiteName: suite)))
        #expect(reloaded.channel("com.spotify.client") == ChannelSetting(volume: 0.2, muted: false))
        #expect(reloaded.isAdjusted("com.spotify.client"))
        #expect(reloaded.masterSetting == ChannelSetting(volume: 0.5, muted: true))
    }

    @Test func defaultValueRemovesTheEntry() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults)
        store.setChannel("com.spotify.client", ChannelSetting(volume: 0.2))
        store.setChannel("com.spotify.client", ChannelSetting())
        #expect(!store.isAdjusted("com.spotify.client"))
        #expect(!SettingsStore(defaults: defaults).isAdjusted("com.spotify.client"))
    }

    @Test func pinnedAppsAreNilUntilSetThenPersist() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults)
        #expect(store.pinnedApps == nil)

        let apps = [PinnedApp(bundleID: "com.spotify.client", name: "Spotify"),
                    PinnedApp(bundleID: "com.apple.Safari", name: "Safari", isEnabled: false)]
        store.pinnedApps = apps
        #expect(SettingsStore(defaults: defaults).pinnedApps == apps)

        // An emptied list stays empty instead of reverting to "never set" (which would re-seed defaults).
        store.pinnedApps = []
        #expect(SettingsStore(defaults: defaults).pinnedApps == [])
    }
}
