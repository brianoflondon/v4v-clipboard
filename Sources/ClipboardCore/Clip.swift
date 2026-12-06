import Foundation

public struct Clip: Identifiable, Equatable, Codable {
    public enum Kind: String, Codable, Equatable {
        case text
        case image
        case files
        case password
    }

    public var id: UUID
    public var kind: Kind
    public var locked: Bool
    public var createdAt: Date
    public var text: String?
    public var imageFilename: String?
    public var imageHash: String?
    public var filePaths: [String]?
    public var passwordLabel: String?
    /// Control-1 through Control-9. Nil means the row is older history.
    public var slot: Int?

    public init(
        id: UUID = UUID(),
        kind: Kind,
        locked: Bool = false,
        createdAt: Date = Date(),
        text: String? = nil,
        imageFilename: String? = nil,
        imageHash: String? = nil,
        filePaths: [String]? = nil,
        passwordLabel: String? = nil,
        slot: Int? = nil
    ) {
        self.id = id
        self.kind = kind
        self.locked = locked
        self.createdAt = createdAt
        self.text = text
        self.imageFilename = imageFilename
        self.imageHash = imageHash
        self.filePaths = filePaths
        self.passwordLabel = passwordLabel
        if let slot, (1...9).contains(slot) {
            self.slot = slot
        } else {
            self.slot = nil
        }
    }

    public var sticksInHistory: Bool {
        locked || kind == .password
    }

    public func matchesContent(of other: Clip) -> Bool {
        guard kind == other.kind else { return false }
        switch kind {
        case .text:
            return text == other.text
        case .image:
            return imageHash != nil && imageHash == other.imageHash
        case .files:
            return filePaths == other.filePaths
        case .password:
            return false
        }
    }

    /// Case-insensitive match across the whole copy: text, file names and paths, and password labels.
    public func matchesSearch(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        if contains(needle, in: listPreview) { return true }
        if let text, contains(needle, in: text) { return true }
        if let passwordLabel, contains(needle, in: passwordLabel) { return true }
        if let filePaths {
            for path in filePaths where contains(needle, in: path) || contains(needle, in: URL(fileURLWithPath: path).lastPathComponent) {
                return true
            }
        }
        switch kind {
        case .image:
            return contains(needle, in: "image")
        case .files:
            return contains(needle, in: "files")
        case .password:
            return contains(needle, in: "password")
        case .text:
            return false
        }
    }

    private func contains(_ needle: String, in haystack: String) -> Bool {
        if haystack.localizedStandardContains(needle) { return true }
        let collapsed = haystack.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed != haystack && collapsed.localizedStandardContains(needle)
    }

    public var listPreview: String {
        switch kind {
        case .text:
            let raw = text ?? ""
            let collapsed = raw
                .prefix(500)
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            if collapsed.isEmpty { return "Empty text" }
            if collapsed.count > 180 {
                return String(collapsed.prefix(180)) + "…"
            }
            return String(collapsed)
        case .image:
            return "Image"
        case .files:
            let paths = filePaths ?? []
            if paths.isEmpty { return "Files" }
            let name = URL(fileURLWithPath: paths[0]).lastPathComponent
            if paths.count == 1 { return name }
            return "\(name) and \(paths.count - 1) more"
        case .password:
            let label = passwordLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return label.isEmpty ? "Password" : label
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, locked, createdAt, text, imageFilename, imageHash, filePaths, passwordLabel, slot
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(Kind.self, forKey: .kind)
        locked = try container.decode(Bool.self, forKey: .locked)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        text = try container.decodeIfPresent(String.self, forKey: .text)
        imageFilename = try container.decodeIfPresent(String.self, forKey: .imageFilename)
        imageHash = try container.decodeIfPresent(String.self, forKey: .imageHash)
        filePaths = try container.decodeIfPresent([String].self, forKey: .filePaths)
        passwordLabel = try container.decodeIfPresent(String.self, forKey: .passwordLabel)
        if let rawSlot = try container.decodeIfPresent(Int.self, forKey: .slot), (1...9).contains(rawSlot) {
            slot = rawSlot
        } else {
            slot = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(locked, forKey: .locked)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(text, forKey: .text)
        try container.encodeIfPresent(imageFilename, forKey: .imageFilename)
        try container.encodeIfPresent(imageHash, forKey: .imageHash)
        try container.encodeIfPresent(filePaths, forKey: .filePaths)
        try container.encodeIfPresent(passwordLabel, forKey: .passwordLabel)
        try container.encodeIfPresent(slot, forKey: .slot)
    }
}

public enum PasswordLabel {
    public static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Password" }
        if trimmed.count > 80 { return String(trimmed.prefix(80)) }
        return trimmed
    }
}

public struct StackSnapshot: Codable, Equatable {
    public var version: Int
    public var items: [Clip]

    public init(version: Int = 1, items: [Clip]) {
        self.version = version
        self.items = items
    }
}
