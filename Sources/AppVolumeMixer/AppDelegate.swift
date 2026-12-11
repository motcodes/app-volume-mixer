import AppKit

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: MixerModel?
    private var statusItem: StatusItemController?
    private var updater: Updater?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = MixerModel()
        self.model = model
        let updater = Updater()
        self.updater = updater
        statusItem = StatusItemController(model: model, updater: updater)
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Tear down taps so every app immediately plays at full volume again.
        model?.engine.stopSync()
    }
}
