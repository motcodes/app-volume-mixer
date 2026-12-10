import AppKit
import SwiftUI

/// Owns the single Settings window. The app is a menu bar accessory, so showing it also activates the app.
@MainActor
final class SettingsWindowController {
    private let model: MixerModel
    private var window: NSWindow?

    init(model: MixerModel) {
        self.model = model
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        hosting.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = "App Volume Mixer Settings"
        window.styleMask = [.titled, .closable, .resizable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
