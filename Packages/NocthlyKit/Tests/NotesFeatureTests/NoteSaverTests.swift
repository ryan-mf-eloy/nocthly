import Foundation
import NocthlyCore
@testable import NotesFeature
import Testing

@MainActor
@Suite struct NoteSaverTests {
    @Test func writesInOrder() async {
        let repository = RecordingNotes()
        let saver = NoteSaver(notes: repository)
        let first = note("a"), second = note("b")
        saver.save(first)
        saver.save(second)
        saver.delete(first.id)
        saver.setPinned(true, id: second.id)
        await saver.finish()
        #expect(repository.log.suffix(2) == ["delete ", "save b (pinned)"])
        #expect(repository.stored(first.id) == nil)
        #expect(repository.stored(second.id)?.isPinned == true)
        #expect(saver.pending.isEmpty)
    }

    @Test func skipsVersionsThatAreAlreadyOld() async {
        let repository = RecordingNotes(), gate = Gate()
        repository.state.withLock { $0.writeGate = gate }
        let saver = NoteSaver(notes: repository)
        var text = note("um"), other = note("outra")
        saver.save(text)
        // The first one is being written by now.
        await Task.yield()
        for body in ["um dois", "um dois três"] {
            text.body = body
            saver.save(text)
        }
        saver.save(other)
        other.body = "outra ainda"
        saver.save(other)
        await gate.open()
        await saver.finish()
        #expect(repository.log == ["save um", "save um dois três", "save outra ainda"])
    }

    @Test func aDeletedNoteIsNotWrittenAgain() async {
        let repository = RecordingNotes(), gate = Gate()
        repository.state.withLock { $0.writeGate = gate }
        let saver = NoteSaver(notes: repository)
        let kept = note("fica"), gone = note("sai")
        saver.save(kept)
        await Task.yield()
        saver.save(gone)
        saver.delete(gone.id)
        await gate.open()
        await saver.finish()
        #expect(repository.stored(gone.id) == nil)
        #expect(!repository.log.contains("save sai"))
    }

    @Test func keepsWhatCouldNotBeWritten() async {
        let repository = RecordingNotes()
        repository.state.withLock { $0.failsToWrite = true }
        let saver = NoteSaver(notes: repository)
        let text = note("importante")
        saver.save(text)
        await saver.finish()
        #expect(saver.failures[text.id] == NoteSaver.Failure(note: text, message: "disk full"))

        repository.state.withLock { $0.failsToWrite = false }
        saver.retryFailures()
        await saver.finish()
        #expect(saver.failures.isEmpty)
        #expect(repository.stored(text.id) == text)
    }

    @Test func oneFailureDoesNotStopTheOthers() async {
        let repository = RecordingNotes(), text = note("x")
        repository.state.withLock { $0.failsToWrite = true }
        let saver = NoteSaver(notes: repository)
        var failed: [NoteSaver.Change] = []
        saver.onFailure = { change, _ in failed.append(change) }
        saver.delete(text.id)
        saver.save(text)
        await saver.finish()
        #expect(failed == [.delete(text.id)])
        #expect(saver.failures.keys.contains(text.id))
    }
}
