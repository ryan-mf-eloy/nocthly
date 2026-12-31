import Foundation
import NocthlyCore

/// What has to survive the panel: closing it destroys the screen, with its models.
final class NotesSession {
    let saver: NoteSaver
    /// The note to show when the screen opens on the list.
    var lastNote: UUID?
    /// The note being edited, while the screen is open.
    weak var document: NoteDocument?
    /// Identifies the services, which are a value.
    private weak var owner: AssistantHandoff?

    private static var sessions: [NotesSession] = []

    init(_ services: AppServices) {
        saver = NoteSaver(notes: services.notes)
        owner = services.handoff
    }

    static func current(for services: AppServices) -> NotesSession {
        sessions.removeAll { $0.owner == nil }
        if let session = sessions.first(where: { $0.owner === services.handoff }) { return session }
        let session = NotesSession(services)
        sessions.append(session)
        return session
    }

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
        notch.send(.open(.notes(note: UUID())))
    }

    /// Writes what was typed in the last moments. Await it before quitting.
    public static func finishSaving() async {
        await NotesSession.finishSaving()
    }
}
