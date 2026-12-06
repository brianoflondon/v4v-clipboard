import AppKit
import Foundation

final class ClipboardMonitor {
    var onChange: ((CaptureResult) -> Void)?
    private var timer: Timer?
    private var lastChangeCount = 0

    func start() {
        lastChangeCount = NSPasteboard.general.changeCount
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in
            self?.poll(force: false)
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        poll(force: true)
    }

    func noteOwnChange() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    func poll(force: Bool) {
        let count = NSPasteboard.general.changeCount
        if !force && count == lastChangeCount { return }
        lastChangeCount = count
        onChange?(PasteboardIO.capture())
    }

    deinit {
        timer?.invalidate()
    }
}
