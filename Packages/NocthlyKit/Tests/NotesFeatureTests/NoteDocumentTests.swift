import Foundation
import NocthlyCore
@testable import NotesFeature
import Testing

@MainActor
@Suite struct NoteDocumentTests {
    private let repository = RecordingNotes()
    private let saver: NoteSaver

    init() { saver = NoteSaver(notes: repository) }

    private func open(_ note: Note, isStored: Bool = true, delay: Duration = .milliseconds(15)) -> NoteDocument {
        NoteDocument(
            note, isStored: isStored, saver: saver, assist: NoteAssist(text: FakeWriter(), backends: []),
            autosaveDelay: delay, now: { start.addingTimeInterval(day) }
        )
    }

    @Test func savesOnceAfterThePersonStops() async {
        let document = open(note("a"))
        for text in ["ab", "abc", "abcd"] { document.edit(text) }
        #expect(document.status == .saving)
        #expect(repository.log.isEmpty)
        await eventually { document.status == .saved }
        #expect(repository.log == ["save abcd"])
        #expect(repository.stored(document.id)?.updatedAt == start.addingTimeInterval(day))
    }

    @Test func savesAtOnceWhenAskedAndNotAgainLater() async {
        let document = open(note("a"))
        document.edit("ab")
        document.saveNow()
        await saver.finish()
        #expect(repository.log == ["save ab"])
        try? await Task.sleep(for: .milliseconds(40))
        #expect(repository.log == ["save ab"])
    }

    @Test func savesEvenWhenNobodyHoldsIt() async {
        var document: NoteDocument? = open(note("a"))
        document?.edit("não me perca")
        document = nil
        await eventually { repository.log == ["save não me perca"] }
    }

    @Test func doesNotSaveATextThatIsBackToWhatItWas() async {
        let document = open(note("a"))
        document.edit("ab")
        document.edit("a")
        document.saveNow()
        await saver.finish()
        #expect(repository.log.isEmpty)
    }

    @Test func aNewNoteIsOnlyStoredWhenItHasSomething() async {
        let document = open(note(""), isStored: false)
        #expect(document.status == .new)
        document.edit("  \n")
        document.saveNow()
        await saver.finish()
        #expect(repository.log.isEmpty)
        #expect(document.close())

        document.edit("Oi")
        document.saveNow()
        await saver.finish()
        #expect(repository.log == ["save Oi"])
        #expect(!document.close())
    }

    @Test func aStoredNoteThatWasEmptiedIsKept() async {
        let document = open(note("a"))
        document.edit("")
        #expect(!document.close())
        await saver.finish()
        #expect(repository.log == ["save "])
    }

    @Test func takesAnOutsideChangeWhenThereIsNothingToLose() {
        var stored = note("# Antes")
        let document = open(stored)
        stored.body = "# Depois de tudo"
        document.adopt(stored)
        #expect(document.text == "# Depois de tudo")
        #expect(document.headline.title == "Depois de tudo")
        #expect(document.wordCount == 3)
        #expect(!document.hasUnsavedText)
    }

    @Test func keepsThePersonsTextOverAnOutsideChange() async {
        var stored = note("antes")
        let document = open(stored, delay: .seconds(60))
        document.edit("o que eu escrevi")
        stored.body = "o que veio de fora"
        stored.isPinned = true
        document.adopt(stored)
        #expect(document.text == "o que eu escrevi")
        document.saveNow()
        await saver.finish()
        #expect(repository.log == ["save o que eu escrevi (pinned)"])
    }

    @Test func keepsTheTextOnScreenWhileItIsBeingWritten() async {
        let gate = Gate()
        repository.state.withLock { $0.writeGate = gate }
        let stored = note("antes")
        let document = open(stored)
        document.edit("depois")
        document.saveNow()
        document.adopt(stored)
        #expect(document.text == "depois")
        await gate.open()
        await saver.finish()
        #expect(repository.stored(stored.id)?.body == "depois")
    }

    @Test func showsAFailureUntilItIsSaved() async {
        repository.state.withLock { $0.failsToWrite = true }
        let document = open(note("a"))
        document.edit("ab")
        document.saveNow()
        await saver.finish()
        #expect(document.status == .failed(message: "disk full"))
        repository.state.withLock { $0.failsToWrite = false }
        document.retrySaving()
        await saver.finish()
        #expect(document.status == .saved)
        #expect(repository.stored(document.id)?.body == "ab")
    }

    @Test func countsALongTextInTheBackground() async {
        let document = open(note(String(repeating: "palavra ", count: 5_000)))
        await eventually { document.wordCount == 5_000 }
    }
}
