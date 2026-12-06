import AppKit
import os
import SwiftUI

@main
struct V4VClipboardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var model = AppModel.shared

    var body: some Scene {
        MenuHost(model: model)
    }
}

private struct MenuHost: Scene {
    @ObservedObject var model: AppModel

    var body: some Scene {
        launchHost
            .commands {
                CommandGroup(replacing: .newItem) { }
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") {
                        model.showSettings()
                    }
                    .keyboardShortcut(",", modifiers: .command)
                    Toggle("Open at Login", isOn: Binding(
                        get: { model.openAtLogin },
                        set: { model.setOpenAtLogin($0) }
                    ))
                }
                CommandMenu("Clipboard") {
                    Button(model.windowVisible ? "Hide Clipboard" : "Show Clipboard") {
                        model.toggleWindow()
                    }
                    Button("Add Password") {
                        model.beginCreatePassword()
                    }
                    Divider()
                    Button("Clear Unlocked") {
                        model.showWindow()
                        model.confirmClearUnlocked = true
                    }
                    .disabled(!model.stack.items.contains { !$0.sticksInHistory })
                }
            }
    }

    private var launchHost: some Scene {
        WindowGroup(id: "menu-host") {
            MenuHostView()
        }
        .defaultSize(width: 1, height: 1)
        .windowResizability(.contentSize)
    }
}

/// The WindowGroup window is only there so SwiftUI builds the menu bar. It records its own
/// window so the app can hide that one window instead of every window it does not recognise
/// (recognising nothing else also hides SwiftUI's context menus).
final class MenuHostWindowRegistry {
    static let shared = MenuHostWindowRegistry()
    private var windows: [NSWindow] = []

    func note(_ window: NSWindow) {
        if !windows.contains(where: { $0 === window }) {
            windows.append(window)
        }
    }

    func candidates() -> [NSWindow] {
        windows.filter { window in
            window.alphaValue > 0.01 && window.isVisible
        }
    }
}

struct MenuHostView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let window = nsView.window {
            MenuHostWindowRegistry.shared.note(window)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "com.bol.v4vclipboard", category: "windows")
    private var closedStrayWindows: Set<ObjectIdentifier> = []
    private var debugWindows: Bool { UserDefaults.standard.bool(forKey: "debugWindows") }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppModel.shared.start()
        closeStrayWindows()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowBecameKey(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: nil
        )
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.closeStrayWindows()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    @objc private func windowBecameKey(_ notification: Notification) {
        closeStrayWindows()
    }

    /// The WindowGroup exists so SwiftUI installs the menu bar. The clipboard window is separate.
    /// Only that host window is closed; context menus, sheets, and system panels are left alone.
    private func closeStrayWindows() {
        if debugWindows {
            for window in NSApp.windows {
                let size = window.frame.size
                logger.debug("[scan] \(window.className, privacy: .public) visible=\(window.isVisible) alpha=\(window.alphaValue) w=\(Int(size.width)) h=\(Int(size.height))")
            }
        }
        for window in MenuHostWindowRegistry.shared.candidates() where isStray(window) {
            let id = ObjectIdentifier(window)
            if !closedStrayWindows.contains(id) {
                logger.info("[stray] closing \(window.className, privacy: .public) \"\(window.title, privacy: .public)\"")
                closedStrayWindows.insert(id)
            }
            window.isExcludedFromWindowsMenu = true
            window.collectionBehavior = [.ignoresCycle, .transient]
            window.alphaValue = 0
            window.setFrame(NSRect(x: -10000, y: -10000, width: 1, height: 1), display: false)
            window.orderOut(nil)
        }
    }

    private func isStray(_ window: NSWindow) -> Bool {
        if window is ClipboardPanel { return false }
        if window.isSheet || window.sheetParent != nil { return false }
        if window is NSFontPanel || window is NSColorPanel { return false }
        return true
    }
}
