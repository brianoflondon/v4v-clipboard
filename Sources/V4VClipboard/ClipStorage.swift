import ClipboardCore
import Foundation

final class ClipStorage {
    let root: URL
    private let images: URL
    private let richText: URL
    let snapshotURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        root = base.appendingPathComponent("v4v-clipboard", isDirectory: true)
        images = root.appendingPathComponent("images", isDirectory: true)
        richText = root.appendingPathComponent("richtext", isDirectory: true)
        snapshotURL = root.appendingPathComponent("stack.json")
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: images, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: richText, withIntermediateDirectories: true)
    }

    func imageURL(filename: String) -> URL {
        images.appendingPathComponent(filename)
    }

    func saveImage(_ data: Data, filename: String) throws {
        try data.write(to: imageURL(filename: filename), options: .atomic)
    }

    func imageData(filename: String?) -> Data? {
        guard let filename, !filename.isEmpty else { return nil }
        return try? Data(contentsOf: imageURL(filename: filename))
    }

    func saveRTF(_ data: Data, id: UUID) throws {
        try data.write(to: rtfURL(id: id), options: .atomic)
    }

    func rtfData(id: UUID) -> Data? {
        let url = rtfURL(id: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? Data(contentsOf: url)
    }

    func hasRTF(id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: rtfURL(id: id).path)
    }

    func removeRTF(id: UUID) {
        try? FileManager.default.removeItem(at: rtfURL(id: id))
    }

    func removeResources(id: UUID) {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: images.appendingPathComponent("\(id.uuidString).png"))
        try? fileManager.removeItem(at: rtfURL(id: id))
    }

    func loadSnapshot() -> ClipboardStack {
        guard let data = try? Data(contentsOf: snapshotURL) else {
            return ClipboardStack()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let snapshot = try decoder.decode(StackSnapshot.self, from: data)
            return ClipboardStack(items: snapshot.items)
        } catch {
            let broken = snapshotURL.appendingPathExtension("bad")
            try? FileManager.default.removeItem(at: broken)
            try? FileManager.default.moveItem(at: snapshotURL, to: broken)
            return ClipboardStack()
        }
    }

    func saveSnapshot(_ stack: ClipboardStack) throws {
        var items = stack.items
        for index in items.indices where items[index].kind == .password {
            items[index].text = nil
            items[index].imageFilename = nil
            items[index].imageHash = nil
            items[index].filePaths = nil
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(StackSnapshot(items: items))
        try data.write(to: snapshotURL, options: .atomic)
    }

    private func rtfURL(id: UUID) -> URL {
        richText.appendingPathComponent("\(id.uuidString).rtf")
    }
}
