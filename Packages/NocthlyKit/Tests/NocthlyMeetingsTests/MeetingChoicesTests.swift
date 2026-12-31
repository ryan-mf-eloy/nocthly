import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

/// What the person says about the meeting going on: its event and its language.
struct MeetingChoicesTests {
    private static let start = ManualClock().now()
    private static let planning = event("e1", "Planejamento", with: ["Marina Alves"]), budget = event("e2", "Orçamento", with: ["Theo Brandt"])
    private static let call = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom")

    private static func event(_ id: String, _ title: String, with people: [String]) -> CalendarEvent {
        CalendarEvent(
            id: id, title: title, start: start.addingTimeInterval(-60), end: start.addingTimeInterval(1800), attendees: people,
            joinURL: URL(string: "https://acme.zoom.us/j/1")
        )
    }

    // MARK: Event

    @Test func anotherEventTakesThePlaceOfTheOneTheAppFound() async throws {
        let studio = Studio(calendar: FakeCalendar(items: [Self.planning]))
        let id = try await studio.begin(Self.call)
        await studio.eventuallyLive("the event") { $0.record.meeting.event?.id == "e1" }
        await studio.control.link(to: Self.budget)
        let meeting = try #require(await studio.live?.record.meeting)
        #expect(meeting.event == LinkedEvent(Self.budget) && meeting.title == "Orçamento" && meeting.attendees == ["Theo Brandt"])
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.meeting.event?.id == "e2" && studio.meetings[id]?.meeting.title == "Orçamento")
    }

    @Test func aNameThatThePersonGaveStays() async throws {
        let studio = Studio(calendar: FakeCalendar(items: [Self.planning]))
        let id = try await studio.begin(Self.call, event: Self.planning)
        // When it is created, and with the time it began to listen.
        await eventually("the meeting to be stored") { studio.meetings.writes.withLock { $0[id] == 2 } }
        var stored = try #require(studio.meetings[id]?.meeting)
        stored.title = "Meu nome"
        try await studio.meetings.save(stored)
        await studio.control.link(to: nil)
        let meeting = try #require(await studio.live?.record.meeting)
        #expect(meeting.title == "Meu nome")
        #expect(meeting.event == nil)
        #expect(meeting.attendees.isEmpty)
        await studio.control.stop()
    }

    /// The calendar answers after the person did.
    @Test(arguments: [nil, budget]) func theAppNeverChangesWhatThePersonSaid(choice: CalendarEvent?) async throws {
        let answer = AsyncStream.makeStream(of: Void.self), asked = MutexBox(false)
        var calendar = FakeCalendar(items: [Self.planning])
        calendar.wait = {
            asked.withLock { $0 = true }
            for await _ in answer.stream { break }
        }
        let studio = Studio(calendar: calendar)
        let id = try await studio.begin(Self.call)
        await eventually("the calendar to be asked") { asked.withLock { $0 } }
        await studio.control.link(to: choice)
        answer.continuation.yield()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.meeting.event?.id == choice?.id)
    }

    /// Chosen in the screen of the finished meeting, while its summary is still being written.
    @Test func aChoiceMadeWhileTheSummaryIsWrittenStays() async throws {
        let writing = AsyncStream.makeStream(of: Void.self)
        let studio = Studio(calendar: FakeCalendar(items: [Self.planning]), text: FakeText { request in
            if request.purpose == .summary { for await _ in writing.stream { break } }
            return try await Studio.goodModel(request)
        })
        let id = try await studio.begin(Self.call)
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        await studio.control.stop()
        try await studio.meetings.link(id, to: Self.budget)
        writing.continuation.yield()
        writing.continuation.finish()
        await studio.eventuallyGone()
        let meeting = try #require(studio.meetings[id]?.meeting)
        #expect(meeting.event?.id == "e2" && meeting.title == "Orçamento" && !meeting.summary.isEmpty)
    }

    @Test func theEventIsSuggestedBeforeTheMeetingBegins() async {
        let studio = Studio(calendar: FakeCalendar(items: [Self.planning]))
        #expect(await studio.control.suggestedEvent(for: Self.call)?.id == "e1")
        #expect(await studio.control.suggestedEvent(for: DetectedMeeting(bundleID: "com.microsoft.teams2", appName: "Teams")) == nil)
    }

    // MARK: Language

    @Test func theMeetingBeginsInTheLanguageOfTheLastOne() async throws {
        let studio = Studio { $0.meetings.lastLocale = "en-US" }
        let id = try await studio.begin()
        #expect(studio.transcriber.requests.first?.locale == "en-US")
        #expect(studio.meetings[id]?.meeting.language == "en-US")
        await studio.control.stop()
    }

    @Test func anotherLanguageGoesOnInTheSameMeeting() async throws {
        let studio = Studio(), downloaded = AsyncStream.makeStream(of: Void.self)
        studio.transcriber.changing.withLock {
            $0 = { _, progress in
                progress(0.4)
                for await _ in downloaded.stream { break }
            }
        }
        let id = try await studio.begin()
        await studio.say(.others, "Vamos lançar na quinta.", at: 0)
        let change = Task { await studio.control.setLanguage("en-US") }
        await studio.eventuallyLive("the download") { $0.nextLanguage == .init(locale: "en-US", progress: 0.4) }
        // The one before still hears.
        let during = try #require(await studio.live)
        #expect(during.status == .listening && during.record.meeting.language == "pt-BR")
        await studio.say(.me, "Combinado, até quinta.", at: 4)
        downloaded.continuation.yield()
        await change.value
        let live = try #require(await studio.live)
        #expect(live.record.meeting.language == "en-US" && live.nextLanguage == nil && live.record.segments.count == 2)
        // The same transcription goes on: nothing was closed and opened again.
        #expect(studio.transcriber.requests.count == 1 && studio.transcriber.languages == ["en-US"])
        await studio.control.stop()
        await studio.eventuallyGone()
        #expect(studio.meetings[id]?.meeting.language == "en-US")
    }

    @Test func aLanguageThatCannotBeUsedLeavesTheOneBefore() async throws {
        let studio = Studio()
        studio.transcriber.changing.withLock { $0 = { _, _ in throw FakeFailure() } }
        try await studio.begin()
        let change = Task { await studio.control.setLanguage("en-US") }
        await studio.eventuallyLive("the warning") { $0.warning != nil }
        let live = try #require(await studio.live)
        #expect(live.record.meeting.language == "pt-BR" && live.nextLanguage == nil)
        change.cancel()
        await studio.control.stop()
    }

    @Test func oneThatFailsBeforeAnybodyIsHeardIsTakenBack() async throws {
        let studio = Studio()
        studio.transcriber.changing.withLock { $0 = { _, _ in throw FakeFailure() } }
        _ = try await studio.control.start(Studio.zoom, event: nil, project: nil)
        await eventually("a transcription") { studio.transcriber.requests.count == 1 }
        let change = Task { await studio.control.setLanguage("en-US") }
        await studio.eventuallyLive("the warning") { $0.warning != nil }
        #expect(await studio.live?.record.meeting.language == "pt-BR")
        await studio.control.stop()
        change.cancel()
        #expect(await change.value == false)
    }

    @Test func theLastOfTwoChoicesCounts() async throws {
        let studio = Studio(), first = AsyncStream.makeStream(of: Void.self)
        studio.transcriber.changing.withLock {
            $0 = { locale, _ in
                guard locale == "en-US" else { return }
                for await _ in first.stream { break }
                throw CancellationError()
            }
        }
        try await studio.begin()
        let change = Task { await studio.control.setLanguage("en-US") }
        await studio.eventuallyLive("the first") { $0.nextLanguage?.locale == "en-US" }
        await studio.control.setLanguage("es-ES")
        first.continuation.yield()
        await change.value
        let live = try #require(await studio.live)
        #expect(live.record.meeting.language == "es-ES" && live.nextLanguage == nil && live.warning == nil)
        await studio.control.stop()
    }

    /// "Choose another language", says the message.
    @Test func anotherLanguageBringsBackAMeetingThatStopped() async throws {
        let studio = Studio()
        try await studio.begin()
        studio.transcriber.fail(FakeFailure())
        await studio.eventuallyLive("the failure") { if case .failed = $0.status { true } else { false } }
        await studio.control.setLanguage("en-US")
        await eventually("another transcription") { studio.transcriber.requests.count == 2 }
        #expect(studio.transcriber.requests.last?.locale == "en-US")
        await studio.control.stop()
    }

    @Test func anEngineThatHearsAnyLanguageHasNoneToChange() async throws {
        let studio = Studio { $0.meetings.engine = .multilingual }
        let id = try await studio.begin()
        await studio.control.setLanguage("en-US")
        #expect(studio.transcriber.languages.isEmpty)
        #expect(studio.meetings[id]?.meeting.language == nil)
        await studio.control.stop()
    }
}
