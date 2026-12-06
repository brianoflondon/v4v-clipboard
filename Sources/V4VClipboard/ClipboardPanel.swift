import AppKit
import os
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
    private let logger = Logger(subsystem: "com.bol.v4vclipboard", category: "window")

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
        panel.onCancel = { [weak self] in
            self?.logger.info("cancelOperation on the clipboard window, hiding it")
            self?.hide()
        }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification,
                     NSWindow.didDeminiaturizeNotification] {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(windowEvent(_:)),
                name: name,
                object: panel
            )
        }
        let host = NSHostingController(rootView: ClipboardWindowView())
        // The stack view is flexible. Don't let SwiftUI resize the panel to its ideal height.
        host.sizingOptions = []
        panel.contentViewController = host
        host.view.autoresizingMask = [.width, .height]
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

    @objc private func windowEvent(_ notification: Notification) {
        let window = notification.object as? NSWindow
        let frame = window?.frame
        logger.info("[window] \(notification.name.rawValue, privacy: .public) visible=\(window?.isVisible ?? false) x=\(Int(frame?.origin.x ?? 0)) y=\(Int(frame?.origin.y ?? 0)) w=\(Int(frame?.size.width ?? 0)) h=\(Int(frame?.size.height ?? 0))")
    }

    func show() {
        if panel.isMiniaturized {
            panel.deminiaturize(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        AppModel.shared.windowVisible = true
        let shownFrame = panel.frame
        logger.info("[panel] shown x=\(Int(shownFrame.origin.x)) y=\(Int(shownFrame.origin.y)) w=\(Int(shownFrame.size.width)) h=\(Int(shownFrame.size.height))")
    }

    func hide() {
        panel.orderOut(nil)
        AppModel.shared.windowVisible = false
        logger.info("[panel] hidden")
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
