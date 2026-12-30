import Foundation

public struct Note: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Markdown. The title is derived from the first non-empty line.
    public var body: String
    public var isPinned: Bool
    public var createdAt: Date
    public var updatedAt: Date
    /// The meeting this note came from.
    public var meetingID: UUID?

    public init(
        id: UUID = UUID(), body: String = "", isPinned: Bool = false,
        createdAt: Date = Date(), updatedAt: Date = Date(), meetingID: UUID? = nil
    ) {
        self.id = id
        self.body = body
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.meetingID = meetingID
    }

    public var title: String {
        let line = body.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        var title = Substring(line)
        while let first = title.first, first == "#" { title = title.dropFirst() }
        for marker in ["- [ ] ", "- [x] ", "- ", "* ", "> "] where title.hasPrefix(marker) {
            title = title.dropFirst(marker.count)
            break
        }
        let cleaned = title.trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? L("Nota sem título", "Untitled note") : cleaned
    }
}

public struct NoteSearchHit: Hashable, Identifiable, Sendable {
    public var note: Note
    /// Matching fragment, plain text.
    public var snippet: String
    public var id: UUID { note.id }
    public init(note: Note, snippet: String) {
        self.note = note
        self.snippet = snippet
    }
}

public protocol NotesRepository: Sendable {
    /// Pinned first, then most recently updated.
    func notes() async throws -> [Note]
    func note(id: UUID) async throws -> Note?
    func save(_ note: Note) async throws
    func delete(id: UUID) async throws
    func search(_ query: String, limit: Int) async throws -> [NoteSearchHit]
    func changes() -> AsyncStream<Void>
}
