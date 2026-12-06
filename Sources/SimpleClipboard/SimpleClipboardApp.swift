import AppKit
import SwiftUI

@main
struct SimpleClipboardApp: App {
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
            EmptyView()
        }
        .defaultSize(width: 1, height: 1)
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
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
    private func closeStrayWindows() {
        for window in NSApp.windows where isStray(window) {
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
