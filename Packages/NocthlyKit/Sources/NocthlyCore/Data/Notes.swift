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
    public var projectID: UUID?
    /// The meeting of the calendar it was written in. One made from a meeting is with the event of that meeting.
    public var event: LinkedEvent?

    public init(
        id: UUID = UUID(), body: String = "", isPinned: Bool = false,
        createdAt: Date = Date(), updatedAt: Date = Date(), meetingID: UUID? = nil, projectID: UUID? = nil,
        event: LinkedEvent? = nil
    ) {
        self.id = id
        self.body = body
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.meetingID = meetingID
        self.projectID = projectID
        self.event = event
    }

    public var title: String {
        // Lists ask for many titles, so only the first line is read.
        let start = body.firstIndex { !$0.isWhitespace } ?? body.endIndex
        let line = body[start...].prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)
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

extension Note {
    /// A new note that keeps the other version of a text changed in two places, so that neither is lost.
    public static func conflictCopy(of body: String, updatedAt: Date, meetingID: UUID? = nil, projectID: UUID? = nil, event: LinkedEvent? = nil) -> Note {
        Note(body: markedAsConflict(body), updatedAt: updatedAt, meetingID: meetingID, projectID: projectID, event: event)
    }

    private static func markedAsConflict(_ body: String) -> String {
        let mark = L("(conflito)", "(conflict)")
        guard let start = body.firstIndex(where: { !$0.isWhitespace }) else { return mark }
        let end = body[start...].firstIndex(where: \.isNewline) ?? body.endIndex
        // Text added to these lines would break them.
        if ["```", "~~~", "|", "!["].contains(where: body[start...].hasPrefix) { return "\(mark)\n\n\(body)" }
        return "\(body[..<end]) \(mark)\(body[end...])"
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
    /// - Parameter projectID: `nil` for every project.
    func notes(in projectID: UUID?) async throws -> [Note]
    func note(id: UUID) async throws -> Note?
    /// One that exists keeps its project and its event, so that a copy read before a change does not undo it. Moving is
    /// `ProjectsRepository.assign`, and the event is `link`.
    func save(_ note: Note) async throws
    /// Puts it with an event, or with none.
    func link(_ id: UUID, to event: LinkedEvent?) async throws
    func delete(id: UUID) async throws
    func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [NoteSearchHit]
    func changes() -> AsyncStream<Void>
}

extension NotesRepository {
    public func link(_ id: UUID, to event: LinkedEvent?) async throws {
        guard var note = try await note(id: id) else { return }
        note.event = event
        try await save(note)
    }

    public func notes() async throws -> [Note] { try await notes(in: nil) }
    public func search(_ query: String, limit: Int) async throws -> [NoteSearchHit] { try await search(query, in: nil, limit: limit) }
}
