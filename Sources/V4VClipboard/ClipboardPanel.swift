import AppKit
import SwiftUI

@MainActor
final class ClipboardPanel: NSWindow {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers == "q" {
            NSApp.terminate(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    let panel: ClipboardPanel
    private let autosaveName = "v4v-clipboard.v1"

    override init() {
        panel = ClipboardPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 400),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.title = "V4V Clipboard"
        panel.level = .normal
        panel.collectionBehavior = [.managed, .participatesInCycle]
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.showsResizeIndicator = true
        panel.minSize = NSSize(width: 260, height: 240)
        panel.maxSize = NSSize(width: 860, height: 1400)
        panel.delegate = self
        let host = NSHostingController(rootView: ClipboardWindowView())
        // The stack view is flexible. Don't let SwiftUI resize the panel to its ideal height.
        host.sizingOptions = []
        panel.contentViewController = host
        host.view.autoresizingMask = [.width, .height]
        panel.onCancel = { [weak self] in
            self?.hide()
        }
        restoreFrame()
        panel.setFrameAutosaveName(autosaveName)
    }

    func setKeepsOnTop(_ enabled: Bool) {
        panel.level = enabled ? .floating : .normal
    }

    func setOpacity(_ value: Double) {
        let clamped = min(1, max(0.4, value))
        panel.alphaValue = CGFloat(clamped)
        panel.isOpaque = clamped > 0.995
    }

    func toggle() {
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        if panel.isMiniaturized {
            panel.deminiaturize(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        AppModel.shared.windowVisible = true
    }

    func hide() {
        panel.orderOut(nil)
        AppModel.shared.windowVisible = false
    }

    func makeKeyForEditing() {
        show()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKey()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }

    private func restoreFrame() {
        if panel.setFrameUsingName(autosaveName) {
            return
        }
        placeAtTopRight()
    }

    private func placeAtTopRight() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let size = NSSize(width: 320, height: 400)
        panel.setFrame(NSRect(
            x: visible.maxX - size.width - 20,
            y: visible.maxY - size.height - 20,
            width: size.width,
            height: size.height
        ), display: true)
    }
}
