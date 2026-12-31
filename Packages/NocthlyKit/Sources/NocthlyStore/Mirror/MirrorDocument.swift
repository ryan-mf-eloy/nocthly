import Foundation

/// A mirrored Markdown file: YAML front matter with the note's id, then the note.
struct MirrorDocument: Hashable, Sendable {
    static let idField = "nocthly_id"

    let id: UUID
    /// Front matter lines as found, id included. Whatever other apps keep there is written back.
    private(set) var fields: [String]
    var body: String

    init(id: UUID, body: String) {
        self.id = id
        self.fields = ["\(Self.idField): \(id.uuidString)"]
        self.body = body
    }

    /// `nil` when the text has no front matter with a note id.
    init?(parsing text: String) {
        var text = text[...]
        if text.unicodeScalars.first == "\u{FEFF}" { text.unicodeScalars.removeFirst() }
        // Not `isNewline`: other separators, such as U+2028, are part of the text.
        var lines = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return nil }
        lines.removeFirst()
        guard let end = lines.firstIndex(where: { ["---", "..."].contains($0.trimmingCharacters(in: .whitespaces)) }) else { return nil }
        let fields = lines[..<end].map(String.init)
        guard let id = fields.lazy.compactMap(Self.id(in:)).first else { return nil }
        self.id = id
        self.fields = fields
        body = lines[(end + 1)...].joined(separator: "\n")
        if body.hasSuffix("\n") { body.removeLast() }
    }

    /// Other apps keep something here too, such as tags.
    var hasOtherFields: Bool { fields.count > 1 }

    mutating func takeFields(of other: MirrorDocument) { fields = other.fields }

    private static func id(in line: String) -> UUID? {
        guard line.hasPrefix(idField + ":") else { return nil }
        let value = line.dropFirst(idField.count + 1).prefix { $0 != "#" }
        return UUID(uuidString: value.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'")))
    }

    var text: String {
        (["---"] + fields + ["---"]).joined(separator: "\n") + "\n" + (body.isEmpty ? "" : body + "\n")
    }

    /// Identifies a body across launches. Line endings and blank lines around the text do not count,
    /// because editors change them on their own.
    static func fingerprint(of body: String) -> Int64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        var pendingNewlines = 0
        var isStart = true
        for byte in body.utf8 where byte != UInt8(ascii: "\r") {
            if byte == UInt8(ascii: "\n") {
                pendingNewlines += 1
                continue
            }
            if !isStart {
                for _ in 0..<pendingNewlines { hash = (hash ^ 0x0A) &* 0x100_0000_01b3 }
            }
            pendingNewlines = 0
            isStart = false
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
        }
        return Int64(bitPattern: hash)
    }
}
