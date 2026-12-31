/// Notes kept together with the meetings, so that the first note of a meeting is born where its meeting is.
///
/// Saving a note with a project read before leaves it behind when the meeting moves in between.
public protocol MeetingNoteCreating: NotesRepository {
    /// Saves a new note in the project that its meeting is in at this very moment. Without that meeting, in its own.
    func create(_ note: Note) async throws
}
