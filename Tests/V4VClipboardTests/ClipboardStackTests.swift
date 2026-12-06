import XCTest
@testable import ClipboardCore

final class ClipboardStackTests: XCTestCase {
    func testNewestCopyLandsInTheFirstSlot() {
        var stack = ClipboardStack(maxUnlocked: 10)
        XCTAssertEqual(stack.insertUnlocked(text("a")), .inserted)
        XCTAssertEqual(stack.insertUnlocked(text("b")), .inserted)
        XCTAssertEqual(stack.item(inSlot: 1)?.text, "b")
        XCTAssertEqual(stack.item(inSlot: 2)?.text, "a")
        XCTAssertEqual(labels(stack), ["b", "a"])
    }

    func testLockedRowsStayOnTheirNumbers() {
        var stack = ClipboardStack(maxUnlocked: 10)
        stack.insertLocked(password("Bank"))
        stack.insertLocked(text("address", locked: true))
        XCTAssertEqual(stack.insertUnlocked(text("newest")), .inserted)
        XCTAssertEqual(labels(stack), ["pw:Bank", "address", "newest"])
        XCTAssertEqual(locks(stack), [true, true, false])
        XCTAssertEqual(stack.item(inSlot: 1)?.passwordLabel, "Bank")
        XCTAssertEqual(stack.item(inSlot: 3)?.text, "newest")
    }

    func testLockStaysOnItsNumber() {
        var stack = ClipboardStack(maxUnlocked: 10)
        _ = stack.insertUnlocked(text("a"))
        _ = stack.insertUnlocked(text("b"))
        _ = stack.insertUnlocked(text("c"))
        let target = stack.items.first { $0.text == "a" }!
        stack.setLocked(id: target.id, locked: true)
        XCTAssertEqual(stack.item(inSlot: 1)?.text, "c")
        XCTAssertEqual(stack.item(inSlot: 2)?.text, "b")
        XCTAssertEqual(stack.item(inSlot: 3)?.text, "a")
        XCTAssertEqual(locks(stack), [false, false, true])
    }

    func testUnlockStaysOnItsSlot() {
        var stack = ClipboardStack(maxUnlocked: 10)
        stack.insertLocked(password("Bank"))
        stack.insertLocked(text("kept", locked: true))
        _ = stack.insertUnlocked(text("plain"))
        let kept = stack.items.first { $0.text == "kept" }!
        stack.setLocked(id: kept.id, locked: false)
        XCTAssertEqual(labels(stack), ["pw:Bank", "kept", "plain"])
        XCTAssertEqual(locks(stack), [true, false, false])
        XCTAssertEqual(stack.item(inSlot: 2)?.text, "kept")
    }

    func testDuplicateOfTopUnlockedIsIgnored() {
        var stack = ClipboardStack(maxUnlocked: 10)
        _ = stack.insertUnlocked(text("a"))
        _ = stack.insertUnlocked(text("b"))
        XCTAssertEqual(stack.insertUnlocked(text("b")), .ignored)
        XCTAssertEqual(labels(stack), ["b", "a"])
    }

    func testOlderDuplicateMovesToTheFirstOpenSlot() {
        var stack = ClipboardStack(maxUnlocked: 10)
        let original = text("a")
        _ = stack.insertUnlocked(original)
        _ = stack.insertUnlocked(text("b"))
        let again = text("a")
        XCTAssertEqual(stack.insertUnlocked(again), .promoted)
        XCTAssertEqual(labels(stack), ["a", "b"])
        XCTAssertEqual(stack.item(inSlot: 1)?.id, original.id)
        XCTAssertNotEqual(stack.item(inSlot: 1)?.id, again.id)
    }

    func testTrimDropsOldestPlainHistoryAndKeepsPasswords() {
        var stack = ClipboardStack(maxUnlocked: 2)
        for number in 1...9 {
            _ = stack.insertUnlocked(text("t\(number)"))
        }
        XCTAssertTrue(stack.olderItems.isEmpty)
        _ = stack.insertUnlocked(text("t10"))
        _ = stack.insertUnlocked(text("t11"))
        _ = stack.insertUnlocked(text("t12"))
        XCTAssertEqual(stack.olderItems.compactMap(\.text), ["t3", "t2"])
        XCTAssertEqual(stack.item(inSlot: 1)?.text, "t12")
        XCTAssertFalse(stack.items.contains { $0.text == "t1" })

        _ = stack.insertUnlocked(password("Token", locked: false))
        for number in 0..<12 {
            _ = stack.insertUnlocked(text("more\(number)"))
        }
        XCTAssertTrue(stack.items.contains { $0.passwordLabel == "Token" })
        XCTAssertLessThanOrEqual(stack.olderItems.filter { !$0.sticksInHistory }.count, 2)
    }

    func testClearUnlockedKeepsLockedRowsAndPasswords() {
        var stack = ClipboardStack(maxUnlocked: 10)
        stack.insertLocked(password("Bank"))
        _ = stack.insertUnlocked(password("Wi-Fi", locked: false))
        _ = stack.insertUnlocked(text("temp"))
        stack.clearUnlocked()
        XCTAssertEqual(labels(stack), ["pw:Bank", "pw:Wi-Fi"])
    }

    func testMakePasswordClearsPlaintextAndLocksInPlace() {
        var stack = ClipboardStack(maxUnlocked: 10)
        stack.insertLocked(password("Bank"))
        _ = stack.insertUnlocked(text("keep"))
        let secretText = "correct horse battery"
        _ = stack.insertUnlocked(text(secretText))
        let id = stack.items.first { $0.text == secretText }!.id
        let stored = stack.makePassword(id: id, label: "  Laptop  ")
        XCTAssertEqual(stored?.kind, .password)
        XCTAssertEqual(stored?.passwordLabel, "Laptop")
        XCTAssertNil(stored?.text)
        XCTAssertEqual(stored?.locked, true)
        XCTAssertEqual(stored?.slot, 2)
        XCTAssertEqual(labels(stack), ["pw:Bank", "pw:Laptop", "keep"])

        let data = try! JSONEncoder().encode(StackSnapshot(items: stack.items))
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains(secretText))
        XCTAssertTrue(json.contains("Laptop"))
    }

    func testInsertLockedPasswordDropsAnyPlaintext() {
        var stack = ClipboardStack(maxUnlocked: 10)
        stack.insertLocked(Clip(kind: .password, text: "s3cret", passwordLabel: "Mail"))
        XCTAssertNil(stack.item(inSlot: 1)?.text)
        XCTAssertEqual(stack.item(inSlot: 1)?.locked, true)
        let data = try! JSONEncoder().encode(StackSnapshot(items: stack.items))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("s3cret"))
    }

    func testImageDuplicateUsesHash() {
        var stack = ClipboardStack(maxUnlocked: 10)
        let first = Clip(kind: .image, imageFilename: "one.png", imageHash: "abc")
        _ = stack.insertUnlocked(first)
        _ = stack.insertUnlocked(text("note"))
        let again = Clip(kind: .image, imageFilename: "two.png", imageHash: "abc")
        XCTAssertEqual(stack.insertUnlocked(again), .promoted)
        XCTAssertEqual(stack.item(inSlot: 1)?.id, first.id)
        XCTAssertEqual(stack.item(inSlot: 1)?.imageFilename, "one.png")
    }

    func testMoveNumberOneToSlotSevenLeavesTheOthersAndLocksIt() {
        var stack = ClipboardStack(items: [
            text("list"),
            text("registered"),
            text("passwords"),
            text("useful"),
            text("note")
        ])
        let id = stack.item(inSlot: 1)!.id
        stack.move(id: id, toSlot: 7)

        XCTAssertNil(stack.item(inSlot: 1))
        XCTAssertEqual(stack.item(inSlot: 2)?.text, "registered")
        XCTAssertEqual(stack.item(inSlot: 3)?.text, "passwords")
        XCTAssertEqual(stack.item(inSlot: 4)?.text, "useful")
        XCTAssertEqual(stack.item(inSlot: 5)?.text, "note")
        XCTAssertNil(stack.item(inSlot: 6))
        XCTAssertEqual(stack.item(inSlot: 7)?.text, "list")
        XCTAssertEqual(stack.item(inSlot: 7)?.locked, true)
        XCTAssertNil(stack.item(inSlot: 8))
        XCTAssertNil(stack.item(inSlot: 9))

        _ = stack.insertUnlocked(text("fresh"))
        XCTAssertEqual(stack.item(inSlot: 1)?.text, "fresh")
        XCTAssertEqual(stack.item(inSlot: 1)?.locked, false)
        XCTAssertEqual(stack.item(inSlot: 2)?.text, "registered")
        XCTAssertEqual(stack.item(inSlot: 5)?.text, "note")
        XCTAssertEqual(stack.item(inSlot: 7)?.text, "list")
        XCTAssertEqual(stack.item(inSlot: 7)?.locked, true)
    }

    func testMoveToAnOccupiedSlotSwaps() {
        var stack = ClipboardStack(items: [text("a"), text("b")])
        let first = stack.item(inSlot: 1)!
        let second = stack.item(inSlot: 2)!
        stack.move(id: first.id, toSlot: 2)
        XCTAssertEqual(stack.item(inSlot: 2)?.id, first.id)
        XCTAssertEqual(stack.item(inSlot: 2)?.locked, true)
        XCTAssertEqual(stack.item(inSlot: 1)?.id, second.id)
        XCTAssertEqual(stack.item(inSlot: 1)?.locked, false)
    }

    func testNewCopySkipsALockedSlot() {
        var items: [Clip] = []
        for slot in 1...9 {
            var clip = text("s\(slot)")
            clip.slot = slot
            clip.locked = slot == 7
            items.append(clip)
        }
        var stack = ClipboardStack(items: items, maxUnlocked: 30)
        _ = stack.insertUnlocked(text("fresh"))
        XCTAssertEqual(stack.item(inSlot: 1)?.text, "fresh")
        XCTAssertEqual(stack.item(inSlot: 6)?.text, "s5")
        XCTAssertEqual(stack.item(inSlot: 7)?.text, "s7")
        XCTAssertEqual(stack.item(inSlot: 7)?.locked, true)
        XCTAssertEqual(stack.item(inSlot: 8)?.text, "s6")
        XCTAssertEqual(stack.item(inSlot: 9)?.text, "s8")
        XCTAssertEqual(stack.olderItems.map(\.text), ["s9"])
    }

    func testMissingSlotKeyDecodesAndKeepsListOrder() throws {
        let json = """
        {"version":1,"items":[
          {"createdAt":"2026-12-05T14:52:52Z","id":"4A2A26CF-7C15-4CF7-85F8-E6D03B4200FF","kind":"text","locked":false,"text":"list"},
          {"createdAt":"2026-12-05T14:52:49Z","id":"7AB4E1BD-B4C7-434B-B3B2-EC6FC93E4290","kind":"text","locked":false,"text":"registered"}
        ]}
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(StackSnapshot.self, from: json)
        let stack = ClipboardStack(items: snapshot.items)
        XCTAssertEqual(stack.item(inSlot: 1)?.text, "list")
        XCTAssertEqual(stack.item(inSlot: 2)?.text, "registered")
        XCTAssertEqual(stack.item(inSlot: 1)?.locked, false)
    }

    func testRandomOperationsKeepUniqueSlots() {
        var state: UInt64 = 1
        func next(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1
            return Int(state % UInt64(upper))
        }

        var stack = ClipboardStack(maxUnlocked: 6)
        for _ in 0..<300 {
            switch next(7) {
            case 0:
                _ = stack.insertUnlocked(text("t\(next(10_000))"))
            case 1:
                stack.insertLocked(password("p\(next(10_000))"))
            case 2:
                guard !stack.items.isEmpty else { continue }
                stack.setLocked(id: stack.items[next(stack.items.count)].id, locked: true)
            case 3:
                guard !stack.items.isEmpty else { continue }
                stack.setLocked(id: stack.items[next(stack.items.count)].id, locked: false)
            case 4:
                guard !stack.items.isEmpty else { continue }
                stack.remove(id: stack.items[next(stack.items.count)].id)
            case 5:
                if let textItem = stack.items.first(where: { $0.kind == .text }) {
                    _ = stack.makePassword(id: textItem.id, label: "made")
                } else {
                    stack.clearUnlocked()
                }
            default:
                guard !stack.items.isEmpty else { continue }
                stack.move(id: stack.items[next(stack.items.count)].id, toSlot: next(9) + 1)
            }
            let slots = stack.items.compactMap(\.slot)
            XCTAssertEqual(Set(slots).count, slots.count)
            XCTAssertTrue(slots.allSatisfy { (1...9).contains($0) })
            let ids = stack.items.map(\.id)
            XCTAssertEqual(Set(ids).count, ids.count)
            XCTAssertLessThanOrEqual(stack.olderItems.filter { !$0.sticksInHistory }.count, stack.maxUnlocked)
        }
    }

    func testUpdateTextKeepsSlotAndLock() {
        var clip = text("old")
        clip.slot = 7
        clip.locked = true
        var stack = ClipboardStack(items: [clip])
        stack.updateText(id: clip.id, text: "edited")
        XCTAssertEqual(stack.item(inSlot: 7)?.text, "edited")
        XCTAssertEqual(stack.item(inSlot: 7)?.locked, true)
        XCTAssertEqual(stack.item(inSlot: 7)?.id, clip.id)
    }

    func testSearchMatchesTextFilesAndLabelsAcrossSlots() {
        let long = "prefix \(String(repeating: "x", count: 200)) unique-needle"
        var stack = ClipboardStack(maxUnlocked: 5)
        _ = stack.insertUnlocked(text(long))
        stack.insertLocked(password("Bank login"))
        var files = Clip(kind: .files, filePaths: ["/Users/bol/Documents/report.pdf"])
        files.slot = nil
        stack.items.append(files)
        var image = Clip(kind: .image, imageHash: "abc")
        image.slot = nil
        stack.items.append(image)

        let hits = stack.items.filter { $0.matchesSearch("unique-needle") }
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.text, long)
        XCTAssertEqual(stack.items.filter { $0.matchesSearch("bank") }.map(\.passwordLabel), ["Bank login"])
        XCTAssertEqual(stack.items.filter { $0.matchesSearch("report.pdf") }.count, 1)
        XCTAssertEqual(stack.items.filter { $0.matchesSearch("image") }.map(\.kind), [.image])
        XCTAssertTrue(stack.items.allSatisfy { $0.matchesSearch("  ") })
        XCTAssertTrue(text("hello\nworld").matchesSearch("hello world"))
    }

    func testPasswordLabelNormalize() {
        XCTAssertEqual(PasswordLabel.normalize("  "), "Password")
        XCTAssertEqual(PasswordLabel.normalize("  Mail  "), "Mail")
        XCTAssertEqual(PasswordLabel.normalize(String(repeating: "a", count: 100)).count, 80)
    }

    private func text(_ value: String, locked: Bool = false) -> Clip {
        Clip(kind: .text, locked: locked, text: value)
    }

    private func password(_ label: String, locked: Bool = true) -> Clip {
        Clip(kind: .password, locked: locked, passwordLabel: label)
    }

    private func labels(_ stack: ClipboardStack) -> [String] {
        stack.items.map { item in
            switch item.kind {
            case .password:
                return "pw:\(item.passwordLabel ?? "")"
            case .image:
                return "img:\(item.imageHash ?? "")"
            case .files:
                return "files"
            case .text:
                return item.text ?? ""
            }
        }
    }

    private func locks(_ stack: ClipboardStack) -> [Bool] {
        stack.items.map(\.locked)
    }
}
