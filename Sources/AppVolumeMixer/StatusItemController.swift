import AppKit
import Observation
import SwiftUI

/// Menu bar knob plus a borderless, fully transparent panel, so the glass modules float on their own
/// (MenuBarExtra always draws its own panel backdrop).
@MainActor
final class StatusItemController: NSObject {
    private let model: MixerModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel: FloatingPanel
    private let settingsWindow: SettingsWindowController
    private var outsideClickMonitor: Any?
    /// Clicking the knob while open makes the panel resign key (closing it) before the click lands.
    private var lastClose = Date.distantPast

    init(model: MixerModel, updater: Updater) {
        self.model = model
        settingsWindow = SettingsWindowController(model: model, updater: updater)
        // The panel's content is built before `self` exists; route its Settings button through this box.
        var openSettings: (() -> Void)?
        panel = FloatingPanel(content: MixerPanel(model: model, onOpenSettings: { openSettings?() }))
        super.init()
        openSettings = { [weak self] in self?.showSettings() }

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggle)
            button.setAccessibilityLabel("App Volume Mixer")
        }
        panel.onClose = { [weak self] in self?.didClose() }
        NotificationCenter.default.addObserver(self, selector: #selector(panelDidResize),
                                               name: NSWindow.didResizeNotification, object: panel)
        trackIcon()
    }

    private func showSettings() {
        panel.close()
        settingsWindow.show()
    }

    // MARK: Icon

    /// Redraws the knob whenever the All Apps level changes.
    private func trackIcon() {
        let master = withObservationTracking {
            model.snapshot.master
        } onChange: { [weak self] in
            DispatchQueue.main.async { self?.trackIcon() }
        }
        statusItem.button?.image = VolumeKnobGlyph.menuBarImage(level: master.volume, muted: master.muted)
    }

    // MARK: Panel

    @objc private func toggle() {
        if panel.isVisible {
            panel.close()
        } else if Date().timeIntervalSince(lastClose) > 0.25 {
            show()
        }
    }

    private func show() {
        position()
        panel.present()
        statusItem.button?.highlight(true)
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.panel.close() }
        }
    }

    private func didClose() {
        lastClose = Date()
        statusItem.button?.highlight(false)
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    /// Hangs the panel just below the knob, keeping its top edge fixed as content grows or shrinks.
    private func position() {
        guard let buttonWindow = statusItem.button?.window else { return }
        let anchor = buttonWindow.frame
        let screen = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let size = panel.frame.size
        var x = anchor.midX - size.width / 2
        x = min(max(x, screen.minX + 6), screen.maxX - size.width - 6)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: anchor.minY - 2))
    }

    @objc private func panelDidResize() {
        if panel.isVisible { position() }
    }
}

/// Borderless, clear panel that can take key focus (sliders, ⌘Q) without activating the app.
/// It resizes itself to the SwiftUI content's ideal size, keeping its top edge where it is, and opens and
/// closes like Control Center: a quick fade with a blur and a slight scale from the top.
final class FloatingPanel: NSPanel {
    var onClose: (() -> Void)?

    private let presentation = Presentation()
    private var isClosing = false

    init<Content: View>(content: Content) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        appearance = NSAppearance(named: .darkAqua)
        let sized = PresentedContent(presentation: presentation, content: content)
            .fixedSize()
            .onGeometryChange(for: CGSize.self, of: \.size) { [weak self] size in
                self?.fit(size)
            }
        let hosting = NSHostingView(rootView: sized)
        hosting.sizingOptions = []
        contentView = hosting
        setContentSize(hosting.fittingSize)
    }

    /// Orders the panel in hidden, then animates the content in on the next frame.
    func present() {
        isClosing = false
        presentation.isShown = false
        makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [presentation] in
            withAnimation(.smooth(duration: 0.22)) { presentation.isShown = true }
        }
    }

    private func fit(_ size: CGSize) {
        guard size.width > 0, size.height > 0, size != frame.size else { return }
        let top = frame.maxY
        setFrame(NSRect(x: frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        close()
    }

    override func cancelOperation(_ sender: Any?) {
        close() // Esc
    }

    /// Animates the content out, then closes the window. Repeated calls while closing are ignored.
    override func close() {
        guard isVisible, !isClosing else { return }
        isClosing = true
        withAnimation(.easeIn(duration: 0.16)) {
            presentation.isShown = false
        } completion: { [weak self] in
            guard let self, isClosing else { return } // reopened mid-animation
            isClosing = false
            orderOutAndNotify()
        }
    }

    private func orderOutAndNotify() {
        super.close()
        onClose?()
    }
}

@Observable
private final class Presentation {
    var isShown = false
}

private struct PresentedContent<Content: View>: View {
    let presentation: Presentation
    let content: Content

    var body: some View {
        content
            .opacity(presentation.isShown ? 1 : 0)
            .blur(radius: presentation.isShown ? 0 : 8)
            .scaleEffect(presentation.isShown ? 1 : 0.96, anchor: .top)
    }
}
