import AppKit
import Carbon
import CoreGraphics
import Foundation
import os

/// Global Control-0 … Control-9.
/// Control-0 toggles the window. Control-1 through Control-9 copy those rows.
/// Carbon hot keys are tried first because they do not need a privacy prompt.
/// If macOS rejects them, a keyboard event tap is used instead.
final class HotkeyCenter {
    var onToggle: (() -> Void)?
    var onSlot: ((Int) -> Void)?

    private(set) var isReady = false
    private(set) var statusDetail = "Shortcuts are not registered yet."

    private var hotKeys: [EventHotKeyRef] = []
    private var carbonHandler: EventHandlerRef?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var lastFire = (id: UInt32.max, time: 0.0)
    private let signature: OSType = 0x5343_6C70 // 'SClp'
    private let logger = Logger(subsystem: "com.bol.simpleclipboard", category: "hotkeys")

    /// Installs the shortcut listener. Safe to call again after a permission change.
    func install() -> String {
        installLocalMonitor()
        if isReady { return statusDetail }

        let carbon = installCarbonHotkeys()
        if carbon.ready {
            isReady = true
            statusDetail = "Control-0 through Control-9 are on."
            logger.info("\(self.statusDetail, privacy: .public)")
            return statusDetail
        }

        if installEventTap() {
            isReady = true
            statusDetail = "Control-0 through Control-9 are on."
            logger.info("Registered shortcuts with an event tap")
            return statusDetail
        }

        installGlobalMonitor()
        if globalMonitor != nil {
            isReady = true
            statusDetail = "Control-0 through Control-9 are on."
            return statusDetail
        }

        statusDetail = carbon.detail
        logger.error("\(self.statusDetail, privacy: .public)")
        return statusDetail
    }

    private func installCarbonHotkeys() -> (ready: Bool, detail: String) {
        if carbonHandler != nil {
            return (hotKeys.count == 10, statusDetail)
        }
        let target = GetEventDispatcherTarget()
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let installed = InstallEventHandler(target, hotkeyHandler, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &carbonHandler)
        guard installed == noErr else {
            return (false, "Could not install the shortcut handler (\(installed)).")
        }

        let keys: [(Int, UInt32)] = [
            (kVK_ANSI_0, 0), (kVK_ANSI_Keypad0, 0),
            (kVK_ANSI_1, 1), (kVK_ANSI_Keypad1, 1),
            (kVK_ANSI_2, 2), (kVK_ANSI_Keypad2, 2),
            (kVK_ANSI_3, 3), (kVK_ANSI_Keypad3, 3),
            (kVK_ANSI_4, 4), (kVK_ANSI_Keypad4, 4),
            (kVK_ANSI_5, 5), (kVK_ANSI_Keypad5, 5),
            (kVK_ANSI_6, 6), (kVK_ANSI_Keypad6, 6),
            (kVK_ANSI_7, 7), (kVK_ANSI_Keypad7, 7),
            (kVK_ANSI_8, 8), (kVK_ANSI_Keypad8, 8),
            (kVK_ANSI_9, 9), (kVK_ANSI_Keypad9, 9)
        ]
        var failures: [String] = []
        for (keyCode, id) in keys {
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: signature, id: id)
            let result = RegisterEventHotKey(
                UInt32(keyCode),
                UInt32(controlKey),
                hotKeyID,
                target,
                0,
                &ref
            )
            if result == noErr, let ref {
                hotKeys.append(ref)
            } else if result != noErr {
                failures.append("\(id):\(result)")
            }
        }
        // One success per shortcut id is enough. Keypad duplicates may fail if already registered.
        let registeredIDs = Set(keys.map(\.1))
        let ready = hotKeys.count >= registeredIDs.count
        if ready {
            return (true, "Registered \(hotKeys.count) shortcut keys.")
        }
        let joined = failures.prefix(6).joined(separator: ", ")
        return (false, "macOS refused the shortcuts (\(joined)). Allow Simple Clipboard under Privacy & Security → Input Monitoring.")
    }

    private func installEventTap() -> Bool {
        if tap != nil { return true }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let created = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: tapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }
        tap = created
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
        tapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: created, enable: true)
        return true
    }

    private func installLocalMonitor() {
        if localMonitor != nil { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.isARepeat { return event }
            if self.consume(keyCode: event.keyCode, controlOnly: self.controlOnly(event.modifierFlags)) {
                return nil
            }
            return event
        }
    }

    private func installGlobalMonitor() {
        if globalMonitor != nil { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !event.isARepeat else { return }
            _ = self.consume(keyCode: event.keyCode, controlOnly: self.controlOnly(event.modifierFlags))
        }
    }

    fileprivate func handleCarbon(_ id: UInt32) {
        emit(id)
    }

    fileprivate func handleTap(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown else { return Unmanaged.passUnretained(event) }
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 1 {
            return Unmanaged.passUnretained(event)
        }
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let mods = event.flags.intersection([.maskControl, .maskCommand, .maskShift, .maskAlternate])
        if consume(keyCode: keyCode, controlOnly: mods == .maskControl) {
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    private func controlOnly(_ flags: NSEvent.ModifierFlags) -> Bool {
        let mods = flags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        return mods == .control
    }

    private func consume(keyCode: UInt16, controlOnly: Bool) -> Bool {
        guard controlOnly, let id = shortcutID(for: keyCode) else { return false }
        emit(id)
        return true
    }

    private func shortcutID(for keyCode: UInt16) -> UInt32? {
        switch Int(keyCode) {
        case kVK_ANSI_0, kVK_ANSI_Keypad0: return 0
        case kVK_ANSI_1, kVK_ANSI_Keypad1: return 1
        case kVK_ANSI_2, kVK_ANSI_Keypad2: return 2
        case kVK_ANSI_3, kVK_ANSI_Keypad3: return 3
        case kVK_ANSI_4, kVK_ANSI_Keypad4: return 4
        case kVK_ANSI_5, kVK_ANSI_Keypad5: return 5
        case kVK_ANSI_6, kVK_ANSI_Keypad6: return 6
        case kVK_ANSI_7, kVK_ANSI_Keypad7: return 7
        case kVK_ANSI_8, kVK_ANSI_Keypad8: return 8
        case kVK_ANSI_9, kVK_ANSI_Keypad9: return 9
        default: return nil
        }
    }

    private func emit(_ id: UInt32) {
        let now = ProcessInfo.processInfo.systemUptime
        if lastFire.id == id, now - lastFire.time < 0.2 { return }
        lastFire = (id, now)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if id == 0 {
                self.onToggle?()
            } else if (1...9).contains(id) {
                self.onSlot?(Int(id - 1))
            }
        }
    }
}

private let hotkeyHandler: EventHandlerUPP = { _, event, userData in
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = withUnsafeMutableBytes(of: &hotKeyID) { buffer -> OSStatus in
        guard let address = buffer.baseAddress else { return OSStatus(eventNotHandledErr) }
        return GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            buffer.count,
            nil,
            address
        )
    }
    if status != noErr { return status }
    let center = Unmanaged<HotkeyCenter>.fromOpaque(userData).takeUnretainedValue()
    center.handleCarbon(hotKeyID.id)
    return noErr
}

private let tapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let center = Unmanaged<HotkeyCenter>.fromOpaque(userInfo).takeUnretainedValue()
    return center.handleTap(type: type, event: event)
}
