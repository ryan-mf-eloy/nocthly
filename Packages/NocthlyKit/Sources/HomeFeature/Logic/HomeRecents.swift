import Foundation
import NocthlyCore

/// Something the person touched lately, wherever it lives.
nonisolated struct RecentItem: Hashable, Identifiable, Sendable {
    enum Kind: Hashable, Sendable {
        case note, meeting, conversation
        /// `image` is the picture itself; recordings have none.
        case screenshot(image: URL)
        case recording
    }

    var id: UUID
    var kind: Kind
    var title: String
    var date: Date
    var projectID: UUID?

    var route: NotchRoute {
        switch kind {
        case .note: .notes(note: id)
        case .conversation: .assistant(conversation: id)
        case .meeting: .meetings(meeting: id)
        case .screenshot, .recording: .captures(capture: id)
        }
    }

    var kindName: String {
        switch kind {
        case .note: L("Nota", "Note")
        case .conversation: L("Conversa", "Conversation")
        case .meeting: L("Reunião", "Meeting")
        case .screenshot: L("Captura", "Screenshot")
        case .recording: L("Gravação", "Recording")
        }
    }

    init(_ note: Note) {
        self.init(id: note.id, kind: .note, title: note.title, date: note.updatedAt, projectID: note.projectID)
    }

    init(_ conversation: Conversation) {
        let title = conversation.title.isEmpty ? L("Nova conversa", "New conversation") : conversation.title
        self.init(id: conversation.id, kind: .conversation, title: title, date: conversation.updatedAt, projectID: conversation.projectID)
    }

    init(_ meeting: Meeting) {
        self.init(
            id: meeting.id, kind: .meeting, title: meeting.title, date: meeting.endedAt ?? meeting.startedAt, projectID: meeting.projectID
        )
    }

    init(_ capture: CaptureItem) {
        // The first words in the picture say more than a file name made of a date.
        let words = capture.recognizedText.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " ")
        switch capture.kind {
        case .screenshot:
            let title = words.isEmpty ? L("Captura de tela", "Screenshot") : words
            self.init(id: capture.id, kind: .screenshot(image: capture.fileURL), title: title, date: capture.createdAt)
        case .recording:
            self.init(id: capture.id, kind: .recording, title: L("Gravação de tela", "Screen recording"), date: capture.createdAt)
        }
    }

    private init(id: UUID, kind: Kind, title: String, date: Date, projectID: UUID? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.date = date
        self.projectID = projectID
    }

    /// The newest of everything.
    static func merged(_ groups: [[RecentItem]], limit: Int, leavingOut hidden: UUID? = nil) -> [RecentItem] {
        Array(groups.joined().filter { $0.id != hidden }.sorted { ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString) }.prefix(limit))
    }
}

nonisolated enum HomeRecents: Equatable, Sendable {
    case loading
    case failed
    case items([RecentItem])

    /// More would leave no room for their titles.
    static let limit = 3
}
