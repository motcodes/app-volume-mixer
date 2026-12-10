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
    private var outsideClickMonitor: Any?
    /// Clicking the knob while open makes the panel resign key (closing it) before the click lands.
    private var lastClose = Date.distantPast

    init(model: MixerModel) {
        self.model = model
        panel = FloatingPanel(content: MixerPanel(model: model))
        super.init()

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
        panel.makeKeyAndOrderFront(nil)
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
/// It resizes itself to the SwiftUI content's ideal size, keeping its top edge where it is.
final class FloatingPanel: NSPanel {
    var onClose: (() -> Void)?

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
        let sized = content
            .fixedSize()
            .onGeometryChange(for: CGSize.self, of: \.size) { [weak self] size in
                self?.fit(size)
            }
        let hosting = NSHostingView(rootView: sized)
        hosting.sizingOptions = []
        contentView = hosting
        setContentSize(hosting.fittingSize)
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

    override func close() {
        super.close()
        onClose?()
    }
}
