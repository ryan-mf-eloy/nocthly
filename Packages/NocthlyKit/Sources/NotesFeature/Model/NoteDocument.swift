import Foundation
import NocthlyCore
import NocthlyEditor
import Observation

/// The part of the editor that changes text, so that it can be replaced in tests.
protocol NoteEditing: AnyObject {
    var selectedText: String { get }
    func replaceSelection(with markdown: String)
    func replaceAll(with markdown: String)
    func focus()
}

extension EditorController: NoteEditing {}

/// The open note: its text, when it is saved, and the AI that works on it. One per opening, so that undo never crosses
/// from one note to another.
@Observable
final class NoteDocument: Identifiable {
    enum Status: Equatable {
        /// Open and not touched yet.
        case untouched(editedAt: Date)
        case new, saving, saved
        case failed(message: String)
    }

    /// Longer texts are counted off the main actor.
    private static let countedAtOnce = 20_000

    nonisolated let id: UUID
    let controller = EditorController()
    let assist: NoteAssist

    private(set) var text: String
    private(set) var headline: NoteHeadline
    private(set) var wordCount = 0
    /// There is text that was not handed to the saver yet.
    private(set) var hasUnsavedText = false
    private(set) var wasEdited = false
    /// The version last read or handed to the saver.
    private(set) var note: Note
    /// The repository has it, or is about to.
    private(set) var isStored: Bool

    /// Called with each version handed to the saver.
    @ObservationIgnored var onSave: ((Note) -> Void)?
    @ObservationIgnored private let wasStored: Bool
    @ObservationIgnored private let saver: NoteSaver
    @ObservationIgnored private let delay: Duration
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var autosave: Task<Void, Never>?
    @ObservationIgnored private var counting: Task<Void, Never>?

    init(
        _ note: Note, isStored: Bool, saver: NoteSaver, assist: NoteAssist,
        autosaveDelay: Duration = .milliseconds(400), now: @escaping () -> Date = Date.init
    ) {
        id = note.id
        self.note = note
        self.isStored = isStored
        wasStored = isStored
        text = note.body
        headline = NoteHeadline(note.body)
        self.saver = saver
        self.assist = assist
        delay = autosaveDelay
        self.now = now
        if isStored { saver.startsFrom(note) }
        assist.attach(to: self)
        countWords()
    }

    var isBlank: Bool { headline.title == nil && !text.contains { !$0.isWhitespace } }

    var status: Status {
        let isWriting = saver.pending.contains(id)
        if let failure = saver.failures[id], !isWriting { return .failed(message: failure.message) }
        if hasUnsavedText || isWriting { return isStored || !isBlank ? .saving : .new }
        if wasEdited { return .saved }
        return isStored ? .untouched(editedAt: note.updatedAt) : .new
    }

    /// The note as it is on screen, saved or not.
    var current: Note {
        var note = note
        note.body = text
        return note
    }

    // MARK: Editing

    /// What the editor binds to.
    var editorText: String {
        get { text }
        set { edit(newValue) }
    }

    func edit(_ new: String) {
        guard new != text else { return }
        text = new
        hasUnsavedText = true
        wasEdited = true
        updateHeadline()
        autosave?.cancel()
        // Holds the document on purpose: whatever happens to the screen, the text is written.
        autosave = Task { [delay] in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { saveNow() }
        }
    }

    /// Hands the text to the saver without waiting for a pause in the typing.
    func saveNow() {
        autosave?.cancel()
        autosave = nil
        guard hasUnsavedText else { return }
        hasUnsavedText = false
        countWords()
        // A new note with nothing in it is not worth keeping, and one that is back to what it was is already saved.
        guard isStored ? text != note.body || saver.failures[id] != nil : !isBlank else { return }
        note.body = text
        note.updatedAt = now()
        isStored = true
        saver.save(note)
        onSave?(note)
    }

    /// Stores a note that starts with text nobody typed.
    func storeInitialText() {
        hasUnsavedText = true
        saveNow()
    }

    func retrySaving() {
        guard let failure = saver.failures[id] else { return }
        hasUnsavedText ? saveNow() : saver.save(failure.note)
    }

    func setPinned(_ isPinned: Bool) { note.isPinned = isPinned }

    /// Takes a version changed outside the screen, unless it would replace text the person has just written.
    /// The saver then finds the other version when it writes, and keeps it.
    func adopt(_ stored: Note) {
        guard !saver.pending.contains(id), saver.failures[id] == nil else { return }
        isStored = true
        if stored != note { note = stored }
        guard !hasUnsavedText else { return }
        saver.startsFrom(stored)
        guard stored.body != text else { return }
        text = stored.body
        updateHeadline()
        countWords()
    }

    /// Stops everything. The text goes to the saver first.
    /// - Returns: true for a note made in this opening that ended up empty: it should not be left behind.
    func close() -> Bool {
        assist.close()
        saveNow()
        counting?.cancel()
        return isBlank && !wasStored
    }

    /// Stops everything and forgets text not saved yet, for a note being deleted.
    func discard() {
        assist.close()
        autosave?.cancel()
        counting?.cancel()
        hasUnsavedText = false
    }

    private func updateHeadline() {
        let new = NoteHeadline(text)
        if new != headline { headline = new }
    }

    private func countWords() {
        counting?.cancel()
        guard text.utf8.count > Self.countedAtOnce else {
            wordCount = WordCount.count(text)
            return
        }
        counting = Task { [text] in
            let count = await WordCount.countInBackground(text)
            if !Task.isCancelled { wordCount = count }
        }
    }
}
