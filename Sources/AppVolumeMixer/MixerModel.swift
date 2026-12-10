import CoreAudio
import MixerCore
import Observation
import ServiceManagement

@Observable @MainActor
final class MixerModel {
    let engine = MixerEngine(settings: SettingsStore())
    private(set) var snapshot = MixerEngine.Snapshot.initial
    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    private(set) var loginError: String?

    init() {
        engine.onUpdate = { [weak self] snapshot in
            MainActor.assumeIsolated { self?.snapshot = snapshot }
        }
        engine.start()
    }

    func requestPermission() { engine.requestPermission() }

    func setChannel(_ bundleID: String, _ setting: ChannelSetting) {
        engine.setChannel(bundleID: bundleID, setting: setting)
    }

    func setMaster(_ setting: ChannelSetting) { engine.setMaster(setting) }

    func setOutputDevice(uid: String) {
        guard let device = snapshot.outputDevices.first(where: { $0.uid == uid }) else { return }
        engine.setOutputDevice(device.id)
    }

    // MARK: Pinned apps

    func addPinnedApp(bundleID: String, name: String) {
        engine.addPinnedApp(bundleID: bundleID, name: name)
    }

    func removePinnedApp(_ bundleID: String) {
        engine.removePinnedApp(bundleID: bundleID)
    }

    func setPinnedApp(_ bundleID: String, enabled: Bool) {
        engine.setPinnedApp(bundleID: bundleID, enabled: enabled)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
