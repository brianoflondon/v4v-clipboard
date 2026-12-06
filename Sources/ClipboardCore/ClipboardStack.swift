import Foundation

/// Nine fixed slots, plus older history.
///
/// A locked row stays on its number. A new copy fills the first slot that is
/// not locked, pushing other unlocked rows down and skipping locked numbers.
/// The row that falls off slot 9 becomes older history.
public struct ClipboardStack: Equatable {
    public var items: [Clip]
    public var maxUnlocked: Int

    public init(items: [Clip] = [], maxUnlocked: Int = 30) {
        self.items = items
        self.maxUnlocked = maxUnlocked
        if !self.items.isEmpty, self.items.allSatisfy({ $0.slot == nil }) {
            for index in self.items.indices.prefix(9) {
                self.items[index].slot = index + 1
            }
        }
        repairSlots()
        normalizeOrder()
    }

    public enum InsertResult: Equatable {
        case inserted
        case ignored
        case promoted
    }

    public func item(inSlot slot: Int) -> Clip? {
        items.first { $0.slot == slot }
    }

    public var olderItems: [Clip] {
        items.filter { $0.slot == nil }
    }

    @discardableResult
    public mutating func insertUnlocked(_ item: Clip) -> InsertResult {
        var fresh = item
        fresh.locked = false
        fresh.slot = nil
        clearStoredSecret(&fresh)

        if let top = topUnlocked(), top.matchesContent(of: fresh) {
            return .ignored
        }
        if let index = items.firstIndex(where: { !$0.locked && $0.matchesContent(of: fresh) }) {
            var existing = items.remove(at: index)
            existing.createdAt = fresh.createdAt
            existing.locked = false
            existing.slot = nil
            placeIncoming(existing)
            trimPlainHistory()
            checkInvariant()
            return .promoted
        }

        placeIncoming(fresh)
        trimPlainHistory()
        checkInvariant()
        return .inserted
    }

    public mutating func insertLocked(_ item: Clip) {
        var fresh = item
        fresh.locked = true
        fresh.slot = nil
        clearStoredSecret(&fresh)

        if let empty = (1...9).first(where: { self.item(inSlot: $0) == nil }) {
            fresh.slot = empty
            items.append(fresh)
        } else if let index = lowestUnlockedSlotIndex() {
            var displaced = items[index]
            fresh.slot = displaced.slot
            displaced.slot = nil
            items[index] = fresh
            prependOlder(displaced)
        } else {
            prependOlder(fresh)
        }
        trimPlainHistory()
        normalizeOrder()
        checkInvariant()
    }

    /// Pins `id` to `slot` and locks it so later copies do not push it.
    /// An occupant of that slot takes the row's previous slot, or becomes older history.
    public mutating func move(id: UUID, toSlot slot: Int) {
        guard (1...9).contains(slot) else { return }
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let previous = items[index].slot
        if let other = items.firstIndex(where: { $0.slot == slot && $0.id != id }) {
            items[other].slot = previous
        }
        items[index].slot = slot
        items[index].locked = true
        normalizeOrder()
        checkInvariant()
    }

    public mutating func setLocked(id: UUID, locked: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].locked = locked
    }

    public mutating func remove(id: UUID) {
        items.removeAll { $0.id == id }
        checkInvariant()
    }

    /// Drops ordinary unlocked copies. Locked rows and passwords stay.
    public mutating func clearUnlocked() {
        items.removeAll { !$0.sticksInHistory }
        normalizeOrder()
        checkInvariant()
    }

    @discardableResult
    public mutating func makePassword(id: UUID, label: String) -> Clip? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        guard items[index].kind == .text else { return nil }
        items[index].kind = .password
        items[index].locked = true
        items[index].passwordLabel = PasswordLabel.normalize(label)
        items[index].text = nil
        items[index].imageFilename = nil
        items[index].imageHash = nil
        items[index].filePaths = nil
        checkInvariant()
        return items[index]
    }

    public mutating func updateText(id: UUID, text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard items[index].kind == .text else { return }
        items[index].text = text
    }

    public mutating func updatePasswordLabel(id: UUID, label: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard items[index].kind == .password else { return }
        items[index].passwordLabel = PasswordLabel.normalize(label)
        items[index].text = nil
    }

    private func topUnlocked() -> Clip? {
        if let slotted = items.filter({ $0.slot != nil && !$0.locked }).min(by: { $0.slot! < $1.slot! }) {
            return slotted
        }
        return items.first { $0.slot == nil && !$0.locked }
    }

    private func lowestUnlockedSlotIndex() -> Int? {
        items.indices
            .filter { items[$0].slot != nil && !items[$0].locked }
            .min { items[$0].slot! < items[$1].slot! }
    }

    /// Puts a new unlocked row on the first number that is not locked.
    /// Unlocked occupants shift downward. Locked numbers are left alone.
    private mutating func placeIncoming(_ clip: Clip) {
        var carry: Clip? = clip
        if var incoming = carry {
            incoming.locked = false
            incoming.slot = nil
            carry = incoming
        }

        if let start = (1...9).first(where: { item(inSlot: $0)?.locked != true }) {
            for slot in start...9 {
                guard var incoming = carry else { break }
                if let index = items.firstIndex(where: { $0.slot == slot }) {
                    if items[index].locked { continue }
                    var displaced = items[index]
                    incoming.slot = slot
                    items[index] = incoming
                    displaced.slot = nil
                    carry = displaced
                } else {
                    incoming.slot = slot
                    items.append(incoming)
                    carry = nil
                }
            }
        }

        if let leftover = carry {
            prependOlder(leftover)
        }
        normalizeOrder()
    }

    private mutating func prependOlder(_ clip: Clip) {
        var clip = clip
        clip.slot = nil
        if let index = items.firstIndex(where: { $0.slot == nil }) {
            items.insert(clip, at: index)
        } else {
            items.append(clip)
        }
    }

    private func clearStoredSecret(_ clip: inout Clip) {
        guard clip.kind == .password else { return }
        clip.text = nil
        clip.imageFilename = nil
        clip.imageHash = nil
        clip.filePaths = nil
    }

    private mutating func trimPlainHistory() {
        guard maxUnlocked >= 0 else { return }
        while items.filter({ $0.slot == nil && !$0.sticksInHistory }).count > maxUnlocked {
            guard let index = items.lastIndex(where: { $0.slot == nil && !$0.sticksInHistory }) else { return }
            items.remove(at: index)
        }
    }

    private mutating func repairSlots() {
        var seen = Set<Int>()
        for index in items.indices {
            guard let slot = items[index].slot else { continue }
            if !(1...9).contains(slot) || !seen.insert(slot).inserted {
                items[index].slot = nil
            }
        }
    }

    private mutating func normalizeOrder() {
        let slotted = items.filter { $0.slot != nil }.sorted { $0.slot! < $1.slot! }
        let older = items.filter { $0.slot == nil }
        items = slotted + older
    }

    private func checkInvariant() {
        let slots = items.compactMap(\.slot)
        assert(slots.allSatisfy { (1...9).contains($0) })
        assert(Set(slots).count == slots.count)
    }
}
