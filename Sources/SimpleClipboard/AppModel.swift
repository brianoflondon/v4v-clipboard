import AppKit
import ApplicationServices
import ClipboardCore
import Darwin
import Foundation
import os
import ServiceManagement

struct TextEditRequest: Identifiable {
    let id: UUID
    var rich: Bool
    var initial: NSAttributedString
}

struct EditorRequest: Identifiable {
    enum Mode {
        case create
        case edit(UUID)
        case convert(UUID)
    }

    let id = UUID()
    var mode: Mode
    var label: String
    var secret: String
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    static let passwordClipboardSeconds = 45
    static let showNotification = Notification.Name("com.bol.v4vclipboard.show")

    @Published var stack = ClipboardStack()
    @Published var accessibilityTrusted = false
    @Published var hotkeysReady = false
    @Published var hotkeyProblem: String?
    @Published var status: String?
    @Published var windowVisible = false
    @Published var openAtLogin = false
    @Published var copiedID: UUID?
    @Published var editor: EditorRequest?
    @Published var passwordError: String?
    @Published var pendingDeleteID: UUID?
    @Published var confirmClearUnlocked = false
    @Published var windowOpacity = 1.0
    @Published var keepOnTop = false
    @Published var copyOnHover = false
    @Published var pasteAsPlainText = false
    @Published var showingSettings = false
    @Published var textEditor: TextEditRequest?

    let storage = ClipStorage()
    let keychain = KeychainPasswords()
    let monitor = ClipboardMonitor()
    let hotkeys = HotkeyCenter()

    private var panel: PanelController?
    private var started = false
    private var lockFD: Int32 = -1
    private var showObserver: NSObjectProtocol?
    private var accessTimer: Timer?
    private var statusToken = UUID()
    private var flashToken = UUID()
    private var clearTask: Task<Void, Never>?
    private var thumbnails: [UUID: NSImage] = [:]
    private let logger = Logger(subsystem: "com.bol.v4vclipboard", category: "app")
    private static let opacityKey = "windowOpacity"
    private static let keepOnTopKey = "keepOnTop"
    private static let hoverKey = "copyOnHover"
    private static let plainTextKey = "pasteAsPlainText"

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        if !acquireLock() {
            DistributedNotificationCenter.default().post(
                name: Self.showNotification,
                object: nil
            )
            NSApp.terminate(nil)
            return
        }

        NSApp.setActivationPolicy(.regular)
        stack = storage.loadSnapshot()
        observeShowRequests()
        monitor.onChange = { [weak self] result in
            Task { @MainActor in
                self?.ingest(result)
            }
        }
        hotkeys.onToggle = { [weak self] in
            Task { @MainActor in
                self?.toggleWindow()
            }
        }
        hotkeys.onSlot = { [weak self] index in
            Task { @MainActor in
                self?.copySlot(index)
            }
        }
        loadSettings()
        panel = PanelController()
        panel?.setOpacity(windowOpacity)
        panel?.setKeepsOnTop(keepOnTop)
        refreshLoginItem()
        refreshShortcuts()
        if !UserDefaults.standard.bool(forKey: "hasLaunchedBefore") || !hotkeysReady {
            showWindow()
            UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")
        }
        accessTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshShortcuts()
            }
        }
        monitor.start()
    }

    func toggleWindow() {
        panel?.toggle()
    }

    func showWindow() {
        panel?.show()
    }

    func showSettings() {
        panel?.makeKeyForEditing()
        showingSettings = true
    }

    func setWindowOpacity(_ value: Double) {
        let clamped = min(1, max(0.4, value))
        windowOpacity = clamped
        UserDefaults.standard.set(clamped, forKey: Self.opacityKey)
        panel?.setOpacity(clamped)
    }

    func setKeepOnTop(_ enabled: Bool) {
        keepOnTop = enabled
        UserDefaults.standard.set(enabled, forKey: Self.keepOnTopKey)
        panel?.setKeepsOnTop(enabled)
    }

    func setCopyOnHover(_ enabled: Bool) {
        copyOnHover = enabled
        UserDefaults.standard.set(enabled, forKey: Self.hoverKey)
    }

    func setPasteAsPlainText(_ enabled: Bool) {
        pasteAsPlainText = enabled
        UserDefaults.standard.set(enabled, forKey: Self.plainTextKey)
    }

    func copySlot(_ index: Int) {
        guard let clip = stack.item(inSlot: index + 1) else { return }
        copy(id: clip.id)
    }

    func move(id: UUID, toSlot slot: Int) {
        var trial = stack
        trial.move(id: id, toSlot: slot)
        commit(trial)
        setStatus("Moved to slot \(slot).")
    }

    /// `plain` overrides the paste-text setting for this copy. Nil follows the setting.
    func copy(id: UUID, plain: Bool? = nil) {
        guard let clip = stack.items.first(where: { $0.id == id }) else { return }
        let asPlain = plain ?? pasteAsPlainText
        switch clip.kind {
        case .password:
            copyPassword(clip)
        case .image:
            guard let image = storage.imageData(filename: clip.imageFilename) else {
                setStatus("That image file is missing.")
                showWindow()
                return
            }
            PasteboardIO.write(clip, image: image, rtf: nil)
            monitor.noteOwnChange()
            noteCopied(id)
        case .text:
            let formatted = !asPlain && storage.hasRTF(id: clip.id)
            PasteboardIO.write(
                clip,
                image: formatted ? storage.imageData(filename: clip.imageFilename) : nil,
                rtf: formatted ? storage.rtfData(id: clip.id) : nil,
                plainText: !formatted
            )
            monitor.noteOwnChange()
            noteCopied(id)
        case .files:
            PasteboardIO.write(clip, image: nil, rtf: nil)
            monitor.noteOwnChange()
            noteCopied(id)
        }
    }

    func hasRichText(id: UUID) -> Bool {
        storage.hasRTF(id: id)
    }

    func beginEditText(id: UUID) {
        guard let clip = stack.items.first(where: { $0.id == id }), clip.kind == .text else { return }
        let rich = storage.hasRTF(id: id)
        let initial: NSAttributedString
        if let rtf = storage.rtfData(id: id),
           let formatted = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            initial = formatted
        } else {
            initial = NSAttributedString(
                string: clip.text ?? "",
                attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]
            )
        }
        textEditor = TextEditRequest(id: id, rich: rich, initial: initial)
        panel?.makeKeyForEditing()
    }

    func saveTextEdit(id: UUID, attributed: NSAttributedString) {
        let plain = attributed.string
        guard !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            setStatus("The text is empty. Delete the row instead.")
            return
        }
        guard plain.count <= PasteboardIO.maxTextCharacters else {
            setStatus("That text is too long to keep.")
            return
        }
        let wasRich = textEditor?.rich == true
        var trial = stack
        trial.updateText(id: id, text: plain)
        commit(trial)
        let range = NSRange(location: 0, length: attributed.length)
        if (wasRich || PasteboardIO.hasFormatting(attributed)),
           let rtf = attributed.rtf(from: range),
           !rtf.isEmpty {
            try? storage.saveRTF(rtf, id: id)
        } else {
            storage.removeRTF(id: id)
        }
        textEditor = nil
        setStatus("Text updated.")
    }

    func cancelTextEdit() {
        textEditor = nil
    }

    func toggleLock(id: UUID) {
        guard let clip = stack.items.first(where: { $0.id == id }) else { return }
        var trial = stack
        trial.setLocked(id: id, locked: !clip.locked)
        commit(trial)
    }

    func delete(id: UUID) {
        var trial = stack
        trial.remove(id: id)
        commit(trial)
        pendingDeleteID = nil
    }

    func clearUnlocked() {
        var trial = stack
        trial.clearUnlocked()
        commit(trial)
        confirmClearUnlocked = false
    }

    func beginCreatePassword() {
        passwordError = nil
        editor = EditorRequest(mode: .create, label: "", secret: "")
        panel?.makeKeyForEditing()
    }

    func beginEditPassword(id: UUID) {
        guard let clip = stack.items.first(where: { $0.id == id }), clip.kind == .password else { return }
        passwordError = nil
        editor = EditorRequest(mode: .edit(id), label: clip.passwordLabel ?? "", secret: "")
        panel?.makeKeyForEditing()
    }

    func beginConvert(id: UUID) {
        guard let clip = stack.items.first(where: { $0.id == id }),
              clip.kind == .text,
              let secret = clip.text,
              !secret.isEmpty else { return }
        passwordError = nil
        editor = EditorRequest(mode: .convert(id), label: "", secret: secret)
        panel?.makeKeyForEditing()
    }

    func saveEditor(label: String, secret: String) -> Bool {
        guard let editor else { return false }
        switch editor.mode {
        case .create:
            return createPassword(label: label, secret: secret)
        case .edit(let id):
            return updatePassword(id: id, label: label, secret: secret)
        case .convert(let id):
            return convertToPassword(id: id, label: label, secret: secret)
        }
    }

    func cancelEditor() {
        editor = nil
        passwordError = nil
    }

    func passwordSecret(id: UUID) -> String? {
        try? keychain.load(account: id.uuidString)
    }

    func thumbnail(for clip: Clip) -> NSImage? {
        guard clip.imageFilename != nil else { return nil }
        if let image = thumbnails[clip.id] { return image }
        guard let data = storage.imageData(filename: clip.imageFilename),
              let image = NSImage(data: data) else { return nil }
        thumbnails[clip.id] = image
        return image
    }

    func requestAccessibility() {
        CGRequestListenEventAccess()
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
        refreshShortcuts()
    }

    func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            setStatus(error.localizedDescription)
        }
        let state = SMAppService.mainApp.status
        openAtLogin = state == .enabled
        if enabled && state == .requiresApproval {
            setStatus("Approve v4v-clipboard in System Settings, General, Login Items.")
        }
    }

    func setStatus(_ text: String, seconds: Double = 3) {
        status = text
        let token = UUID()
        statusToken = token
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard statusToken == token else { return }
            status = nil
        }
    }

    private func createPassword(label: String, secret: String) -> Bool {
        guard !secret.isEmpty else {
            passwordError = "Enter a password."
            return false
        }
        let id = UUID()
        let normalized = PasswordLabel.normalize(label)
        do {
            try keychain.save(account: id.uuidString, secret: secret, label: normalized)
        } catch let error as KeychainError {
            passwordError = error.message
            return false
        } catch {
            passwordError = error.localizedDescription
            return false
        }
        var trial = stack
        trial.insertLocked(Clip(id: id, kind: .password, passwordLabel: normalized))
        commit(trial)
        editor = nil
        passwordError = nil
        setStatus("Password saved in the Keychain and locked in the first open slot.")
        return true
    }

    private func updatePassword(id: UUID, label: String, secret: String) -> Bool {
        let normalized = PasswordLabel.normalize(label)
        do {
            let stored = secret.isEmpty ? try keychain.load(account: id.uuidString) : secret
            try keychain.save(account: id.uuidString, secret: stored, label: normalized)
        } catch let error as KeychainError {
            passwordError = error.message
            return false
        } catch {
            passwordError = error.localizedDescription
            return false
        }
        var trial = stack
        trial.updatePasswordLabel(id: id, label: normalized)
        commit(trial)
        editor = nil
        passwordError = nil
        setStatus("Password updated.")
        return true
    }

    private func convertToPassword(id: UUID, label: String, secret: String) -> Bool {
        guard !secret.isEmpty else {
            passwordError = "Enter a password."
            return false
        }
        let normalized = PasswordLabel.normalize(label)
        do {
            try keychain.save(account: id.uuidString, secret: secret, label: normalized)
        } catch let error as KeychainError {
            passwordError = error.message
            return false
        } catch {
            passwordError = error.localizedDescription
            return false
        }
        storage.removeResources(id: id)
        thumbnails[id] = nil
        var trial = stack
        _ = trial.makePassword(id: id, label: normalized)
        commit(trial)
        editor = nil
        passwordError = nil
        setStatus("Saved as a locked password. The text copy was removed.")
        return true
    }

    private func copyPassword(_ clip: Clip) {
        let secret: String
        do {
            secret = try keychain.load(account: clip.id.uuidString)
        } catch let error as KeychainError {
            setStatus(error.message)
            showWindow()
            return
        } catch {
            setStatus("Couldn't read that password from the Keychain.")
            showWindow()
            return
        }
        PasteboardIO.writePassword(secret)
        monitor.noteOwnChange()
        schedulePasswordClear(secret)
        noteCopied(clip.id)
    }

    private func schedulePasswordClear(_ secret: String) {
        clearTask?.cancel()
        clearTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(Self.passwordClipboardSeconds) * 1_000_000_000)
            guard !Task.isCancelled else { return }
            if NSPasteboard.general.string(forType: .string) == secret {
                NSPasteboard.general.clearContents()
                monitor.noteOwnChange()
            }
        }
    }

    private func noteCopied(_ id: UUID) {
        let token = UUID()
        flashToken = token
        if copiedID == id {
            copiedID = nil
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 40_000_000)
                guard flashToken == token else { return }
                copiedID = id
                try? await Task.sleep(nanoseconds: 480_000_000)
                guard flashToken == token else { return }
                copiedID = nil
            }
        } else {
            copiedID = id
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 520_000_000)
                guard flashToken == token else { return }
                copiedID = nil
            }
        }
    }

    private func ingest(_ result: CaptureResult) {
        switch result {
        case .ignored:
            return
        case .tooLarge:
            setStatus("Skipped a copy that was too large to keep.")
        case .captured(let captured):
            ingest(captured)
        }
    }

    private func ingest(_ captured: Captured) {
        let id = UUID()
        switch captured {
        case .text(let text, let rtf, let png):
            let clip = Clip(
                id: id,
                kind: .text,
                text: text,
                imageFilename: png == nil ? nil : "\(id.uuidString).png",
                imageHash: png.map(PasteboardIO.sha256Hex)
            )
            storeNew(clip, image: png, rtf: rtf, kindName: "text")
        case .image(let png):
            let clip = Clip(
                id: id,
                kind: .image,
                imageFilename: "\(id.uuidString).png",
                imageHash: PasteboardIO.sha256Hex(png)
            )
            storeNew(clip, image: png, rtf: nil, kindName: "image")
        case .files(let paths):
            let clip = Clip(id: id, kind: .files, filePaths: paths)
            storeNew(clip, image: nil, rtf: nil, kindName: "files")
        }
    }

    private func storeNew(_ clip: Clip, image: Data?, rtf: Data?, kindName: String) {
        var trial = stack
        let result = trial.insertUnlocked(clip)
        switch result {
        case .ignored:
            return
        case .promoted:
            if let rtf, let kept = trial.items.first(where: { !$0.locked && $0.matchesContent(of: clip) }) {
                try? storage.saveRTF(rtf, id: kept.id)
            }
            commit(trial)
            logger.info("Moved an existing \(kindName, privacy: .public) copy into an open slot")
        case .inserted:
            do {
                if let image, let filename = clip.imageFilename {
                    try storage.saveImage(image, filename: filename)
                }
                if let rtf {
                    try storage.saveRTF(rtf, id: clip.id)
                }
                commit(trial)
                logger.info("Stored a \(kindName, privacy: .public) copy")
            } catch {
                storage.removeResources(id: clip.id)
                setStatus("Couldn't save that copy.")
            }
        }
    }

    private func commit(_ trial: ClipboardStack) {
        let before = Set(stack.items.map(\.id))
        stack = trial
        for id in before.subtracting(stack.items.map(\.id)) {
            storage.removeResources(id: id)
            thumbnails[id] = nil
            keychain.delete(account: id.uuidString)
        }
        do {
            try storage.saveSnapshot(stack)
        } catch {
            setStatus("Couldn't save the clipboard list.")
        }
    }

    private func refreshShortcuts() {
        accessibilityTrusted = AXIsProcessTrusted()
        let summary = hotkeys.install()
        hotkeysReady = hotkeys.isReady
        hotkeyProblem = hotkeysReady ? nil : summary
        if hotkeysReady {
            accessTimer?.invalidate()
            accessTimer = nil
        }
    }

    private func loadSettings() {
        if UserDefaults.standard.object(forKey: Self.opacityKey) != nil {
            windowOpacity = min(1, max(0.4, UserDefaults.standard.double(forKey: Self.opacityKey)))
        }
        keepOnTop = UserDefaults.standard.bool(forKey: Self.keepOnTopKey)
        copyOnHover = UserDefaults.standard.bool(forKey: Self.hoverKey)
        pasteAsPlainText = UserDefaults.standard.bool(forKey: Self.plainTextKey)
    }

    private func refreshLoginItem() {
        openAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func observeShowRequests() {
        showObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.showNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                AppModel.shared.showWindow()
            }
        }
    }

    private func acquireLock() -> Bool {
        let url = storage.root.appendingPathComponent("instance.lock")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let fd = open(url.path, O_RDWR)
        if fd < 0 { return true }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            return false
        }
        lockFD = fd
        return true
    }
}
