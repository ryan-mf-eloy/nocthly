import Foundation
import NocthlyCore
import NocthlyDemo
@testable import NotesFeature
import Testing

/// The meeting of the calendar a note was written in.
@MainActor
@Suite struct NoteEventTests {
    private let now = start.addingTimeInterval(day)

    private func event(_ id: String, _ title: String, people: [String] = ["Marina Alves"]) -> CalendarEvent {
        CalendarEvent(id: id, title: title, start: now.addingTimeInterval(-600), end: now.addingTimeInterval(1800), attendees: people)
    }

    private func screen(_ events: [CalendarEvent], _ notes: [Note] = []) async -> Screen {
        let screen = Screen(notes) { $0.calendar = DemoCalendar(events) }
        await screen.load()
        return screen
    }

    @Test func aNoteBegunDuringAMeetingIsKeptWithIt() async {
        let screen = await screen([event("a", "Weekly")], [note("velha", age: 5)])
        #expect(screen.model.document?.note.event == nil)
        screen.model.create()
        await eventually { screen.model.document?.note.event?.id == "a" }
        #expect(screen.repository.log.isEmpty)
        let id = screen.model.document?.id ?? UUID()
        screen.model.document?.edit("decisões")
        await eventually { screen.repository.stored(id)?.event?.title == "Weekly" }
        screen.close()
    }

    @Test(arguments: [[], ["one", "two"], ["alone"]]) func withoutOneMeetingItIsLoose(ids: [String]) async {
        let events = ids.map { event($0, $0, people: $0 == "alone" ? [] : ["Marina Alves"]) }
        let screen = await screen(events)
        screen.model.create(title: "Ideia")
        await eventually { screen.repository.log.count == 1 }
        for _ in 0..<20 { await Task.yield() }
        #expect(screen.model.document?.note.event == nil)
        screen.close()
    }

    @Test func thePersonChangesItAndTheTextStays() async {
        let old = note("velha", age: 5)
        let screen = await screen([event("a", "Weekly")], [old])
        screen.model.document?.edit("velha com mais")
        screen.model.link(to: event("b", "Orçamento"))
        await eventually { screen.repository.stored(old.id)?.event?.id == "b" && screen.repository.stored(old.id)?.body == "velha com mais" }
        #expect(screen.model.document?.note.event?.id == "b")
        screen.model.link(to: nil)
        await eventually { screen.repository.stored(old.id)?.event == nil }
        #expect(screen.model.document?.note.event == nil && screen.model.document?.text == "velha com mais")
        screen.close()
    }

    @Test func whatThePersonSaysWinsOverTheCalendar() async {
        let screen = await screen([event("a", "Weekly")], [note("velha", age: 5)])
        screen.model.create()
        screen.model.link(to: nil)
        for _ in 0..<50 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(screen.model.document?.note.event == nil)
        screen.close()
    }

    @Test func aFailureIsToldAndPutBack() async {
        let old = note("velha", age: 5)
        let screen = await screen([], [old])
        screen.repository.state.withLock { $0.failsToWrite = true }
        screen.model.link(to: event("b", "Orçamento"))
        await eventually { screen.model.toast != nil && screen.model.document?.note.event == nil }
        screen.close()
    }
}
