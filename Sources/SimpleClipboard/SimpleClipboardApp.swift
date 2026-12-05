import AppKit
import SwiftUI

@main
struct SimpleClipboardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
        } label: {
            Image(systemName: "list.clipboard")
        }
        .menuBarExtraStyle(.menu)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppModel.shared.start()
    }
}

private struct MenuContent: View {
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        Button(model.windowVisible ? "Hide Clipboard" : "Show Clipboard") {
            model.toggleWindow()
        }
        Button("Add Password") {
            model.beginCreatePassword()
        }
        Button("Settings…") {
            model.showSettings()
        }
        Toggle("Open at Login", isOn: Binding(
            get: { model.openAtLogin },
            set: { model.setOpenAtLogin($0) }
        ))
        Divider()
        Button("Quit Simple Clipboard") {
            NSApp.terminate(nil)
        }
    }
}
