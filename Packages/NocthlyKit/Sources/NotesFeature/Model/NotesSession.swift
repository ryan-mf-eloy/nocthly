import Foundation
import NocthlyCore

/// What has to survive the panel: closing it destroys the screen, with its models.
final class NotesSession {
    let saver: NoteSaver
    /// The note to show when the screen opens on the list.
    var lastNote: UUID?
    /// The note being edited, while the screen is open.
    weak var document: NoteDocument?
    /// Notes left while the AI was writing in them, or with something it wrote still to be kept or undone.
    private(set) var parked: [UUID: NoteDocument] = [:]
    /// Whether the list is beside the note. Kept between launches.
    var showsList: Bool { didSet { if showsList != oldValue { defaults?.set(showsList, forKey: Self.listKey) } } }
    private let defaults: UserDefaults?
    private static let listKey = "notes.showsList"
    /// Identifies the services, which are a value.
    private weak var owner: AssistantHandoff?

    private static var sessions: [NotesSession] = []

    /// - Parameter defaults: `nil` remembers nothing after the app quits.
    init(_ services: AppServices, defaults: UserDefaults? = nil) {
        saver = NoteSaver(notes: services.notes)
        owner = services.handoff
        self.defaults = defaults
        showsList = defaults?.object(forKey: Self.listKey) as? Bool ?? true
    }

    static func current(for services: AppServices, defaults: UserDefaults? = nil) -> NotesSession {
        sessions.removeAll { $0.owner == nil }
        if let session = sessions.first(where: { $0.owner === services.handoff }) { return session }
        let session = NotesSession(services, defaults: defaults)
        sessions.append(session)
        return session
    }

    /// Keeps a note going without its screen.
    func park(_ document: NoteDocument) {
        document.saveNow()
        parked = parked.filter { $0.value.assist.isUnfinished }
        parked[document.id] = document
    }

    /// The note as it was left, if it was.
    func unpark(_ id: UUID) -> NoteDocument? { parked.removeValue(forKey: id) }

    static func finishSaving() async {
        for session in sessions {
            session.document?.saveNow()
            session.saver.retryFailures()
            await session.saver.finish()
        }
    }
}

/// What the app can ask of the notes from outside the screen.
public enum NotesActions {
    /// Opens a new note with the caret in it. For the quick note shortcut.
    public static func openQuickNote(in notch: NotchModel) {
        notch.write(in: .notes(note: UUID()))
    }

    /// Writes what was typed in the last moments. Await it before quitting.
    public static func finishSaving() async {
        await NotesSession.finishSaving()
    }
}
