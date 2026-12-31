import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import NocthlyShell

@MainActor @Suite struct EventWatchTests {
    /// 5 January 2027, 09:00 UTC, moved by hand.
    private static let nine = Date(timeIntervalSince1970: 1_799_139_600)

    @MainActor private final class FakeClock {
        var now = nine
        /// The moments somebody waits for now.
        private(set) var pending: [Date] = []

        func wait(_ seconds: TimeInterval) async throws {
            let end = now.addingTimeInterval(seconds)
            pending.append(end)
            defer { pending.remove(at: pending.firstIndex(of: end) ?? 0) }
            while now < end { try await Task.sleep(for: .milliseconds(2)) }
        }
    }

    private final class Agenda: CalendarService {
        private let events: MutexBox<[CalendarEvent]>
        private let reads = MutexBox(0)
        private let broadcaster = ChangeBroadcaster<Void>()
        init(_ events: [CalendarEvent]) { self.events = MutexBox(events) }
        var asked: Int { reads.withLock { $0 } }
        /// - Parameter isTold: `false` for an account that does not push what changed on the web.
        func set(_ new: [CalendarEvent], isTold: Bool = true) {
            events.withLock { $0 = new }
            if isTold { broadcaster.send(()) }
        }
        func events(from start: Date, to end: Date) -> [CalendarEvent] {
            reads.withLock { $0 += 1 }
            return events.withLock { $0 }
        }
        func changes() -> AsyncStream<Void> { broadcaster.stream() }
        func addReminder(title: String, notes: String?, due: Date?) {}
    }

    /// A call that belongs to an event of the calendar.
    private struct CallControl: MeetingControlling {
        let event: CalendarEvent
        func live() -> AsyncStream<LiveMeeting?> { AsyncStream { $0.yield(nil) } }
        func mentions() -> AsyncStream<MeetingMention> { AsyncStream { $0.finish() } }
        func detected() -> AsyncStream<DetectedMeeting?> { AsyncStream { $0.yield(DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom")) } }
        func details(of call: DetectedMeeting) -> CallDetails { CallDetails(call: call, event: event) }
        func start(_ meeting: DetectedMeeting?, event: CalendarEvent?, project: UUID?) -> UUID { UUID() }
        func stop() {}
        func takeShot() {}
        func ask(_ question: String, about meetingID: UUID) -> AsyncThrowingStream<String, any Error> { AsyncThrowingStream { $0.finish() } }
        func summarize(meetingID: UUID) {}
    }

    @MainActor private final class Setup {
        let clock = FakeClock()
        let agenda: Agenda
        let notch = NotchModel()
        let settings = SettingsStore(fileURL: nil)
        private let mac = AsyncStream.makeStream(of: MacEvent.self)
        private var tasks: [Task<Void, Never>] = []
        private var watch: EventWatch?

        init(_ events: [CalendarEvent], leads: [Int] = [10], inCallOf event: CalendarEvent? = nil, prepare: (Setup) -> Void = { _ in }) {
            agenda = Agenda(events)
            settings.settings.meetings.minutesBefore = leads
            var services = AppServices.demo()
            services.calendar = agenda
            services.meetingControl = event.map(CallControl.init) ?? DemoMeetingControl(live: nil)
            prepare(self)
            let watch = EventWatch(
                services: services, notch: notch, settings: settings,
                clock: .init(now: { [clock] in clock.now }, wait: { [clock] in try await clock.wait($0) }), mac: mac.stream
            )
            self.watch = watch
            tasks = watch.start()
        }

        func tell(_ event: MacEvent) { mac.continuation.yield(event) }

        func stop() {
            for task in tasks { task.cancel() }
            watch?.stop()
        }

        var notices: [Peek] { notch.state.peeks.filter { $0.event != nil } }
        func move(to minutes: Double) { clock.now = EventWatchTests.at(minutes) }
        func isWaiting(for minutes: Double) -> Bool { clock.pending == [EventWatchTests.at(minutes)] }
        func clear() { for peek in notch.state.peeks { notch.send(.dismissPeek(id: peek.id)) } }
    }

    private static func at(_ minutes: Double) -> Date { nine.addingTimeInterval(minutes * 60) }

    private static func event(_ id: String = "Review", at minutes: Double, link: String? = nil) -> CalendarEvent {
        CalendarEvent(id: id, title: id, start: at(minutes), end: at(minutes + 30), colorHex: "#33B679", joinURL: link.flatMap(URL.init(string:)))
    }

    private func pause() async { try? await Task.sleep(for: .milliseconds(80)) }

    @Test func itWaitsOnceAndTellsAtTheTime() async throws {
        let setup = Setup([Self.event(at: 60, link: "https://us02web.zoom.us/j/1"), Self.event("Later", at: 200)])
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 50) }
        #expect(setup.notices.isEmpty)
        setup.move(to: 50)
        try await until { !setup.notices.isEmpty && setup.isWaiting(for: 190) }
        let notice = try #require(setup.notices.first)
        #expect(setup.notices.count == 1)
        #expect(notice.title == "Review")
        #expect(notice.message.contains("10 min"))
        #expect(notice.service == "zoom")
        #expect(notice.event == Peek.Event(colorHex: "#33B679", joinURL: URL(string: "https://us02web.zoom.us/j/1")))
        #expect(notice.route == .meetings(meeting: nil))
        // It asks for nothing and leaves by itself.
        #expect(notice.actions.isEmpty && notice.duration != nil)
    }

    @Test func aLinkThatIsNotOfTheWebIsNoWayIn() async throws {
        let setup = Setup([Self.event(at: 60, link: "file:///Applications/Calculator.app")])
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 50) }
        setup.move(to: 50)
        try await until { !setup.notices.isEmpty }
        #expect(setup.notices.first?.event?.joinURL == nil)
    }

    @Test func nothingIsToldTwice() async throws {
        let setup = Setup([Self.event(at: 60)])
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 50) }
        setup.move(to: 50)
        try await until { !setup.notices.isEmpty }
        setup.clear()
        setup.agenda.set([Self.event(at: 60)])
        setup.tell(.timeMoved)
        await pause()
        #expect(setup.notices.isEmpty)
        #expect(setup.clock.pending.isEmpty)
    }

    @Test func aCancelledOrMovedMeetingMovesTheWait() async throws {
        let setup = Setup([Self.event(at: 60)])
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 50) }
        setup.agenda.set([Self.event(at: 90)])
        try await until { setup.isWaiting(for: 80) }
        setup.agenda.set([])
        try await until { setup.clock.pending.isEmpty }
        setup.move(to: 80)
        await pause()
        #expect(setup.notices.isEmpty)
    }

    /// An account that does not say what changed is asked again before anything is told.
    @Test func whatWasCancelledInSilenceIsNotTold() async throws {
        let setup = Setup([Self.event(at: 60)])
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 50) }
        setup.agenda.set([], isTold: false)
        let asked = setup.agenda.asked
        setup.move(to: 50)
        try await until { setup.agenda.asked > asked }
        await pause()
        #expect(setup.notices.isEmpty)
    }

    @Test func offMeansNoReadingAndNoWaiting() async throws {
        let setup = Setup([Self.event(at: 60)], leads: [])
        defer { setup.stop() }
        await pause()
        #expect(setup.agenda.asked == 0)
        setup.settings.settings.meetings.minutesBefore = [15]
        try await until { setup.isWaiting(for: 45) }
        setup.settings.settings.meetings.minutesBefore = []
        try await until { setup.clock.pending.isEmpty }
    }

    @Test func aNewChoiceDoesNotTellOfWhatItHasMissed() async throws {
        let setup = Setup([Self.event(at: 60)], leads: [5])
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 55) }
        setup.move(to: 40)
        setup.settings.settings.meetings.minutesBefore = [5, 10, 30]
        try await until { setup.isWaiting(for: 50) }
        #expect(setup.notices.isEmpty)
    }

    @Test func afterTheMacSleptItTellsTheMinutesLeft() async throws {
        let setup = Setup([Self.event(at: 60), Self.event("Begun", at: 50)])
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 40) }
        setup.tell(.away(.locked))
        await pause()
        setup.move(to: 53)
        setup.tell(.timeMoved)
        await pause()
        // Behind the lock screen nobody would see it.
        #expect(setup.notices.isEmpty)
        setup.tell(.back(.locked))
        try await until { !setup.notices.isEmpty }
        #expect(setup.notices.map(\.title) == ["Review"])
        #expect(setup.notices.first?.message.contains("7 min") == true)
    }

    @Test func anotherScreenOfThePanelHoldsItUntilItCloses() async throws {
        let setup = Setup([Self.event(at: 60)]) { $0.notch.send(.open(.notes(note: nil))) }
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 50) }
        setup.move(to: 50)
        await pause()
        #expect(setup.notices.isEmpty)
        setup.move(to: 52)
        setup.notch.send(.close)
        try await until { !setup.notices.isEmpty }
        #expect(setup.notices.first?.message.contains("8 min") == true)
    }

    @Test func theAgendaOnScreenHasToldItAlready() async throws {
        let setup = Setup([Self.event(at: 60)]) { $0.notch.send(.open(.home)) }
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 50) }
        setup.move(to: 50)
        try await until { setup.clock.pending.isEmpty }
        await pause()
        setup.notch.send(.close)
        await pause()
        #expect(setup.notices.isEmpty)
    }

    @Test func openingThePanelTakesItAway() async throws {
        let setup = Setup([Self.event(at: 60)])
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 50) }
        setup.move(to: 50)
        try await until { !setup.notices.isEmpty }
        setup.notch.send(.open(.notes(note: nil)))
        try await until { setup.notices.isEmpty }
    }

    @Test func aMeetingBeingFollowedIsNotDisturbed() async throws {
        let setup = Setup([Self.event(at: 60)]) { $0.notch.send(.activities([.meeting(id: UUID(), startedAt: .now)])) }
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 50) }
        setup.move(to: 50)
        await pause()
        #expect(setup.notices.isEmpty)
        // It ends after the next one began: there is nothing left to say.
        setup.move(to: 61)
        setup.notch.send(.activities([]))
        await pause()
        #expect(setup.notices.isEmpty)
    }

    @Test func nobodyHearsOfTheMeetingTheyAreIn() async throws {
        let setup = Setup([Self.event(at: 60)], inCallOf: Self.event(at: 60))
        defer { setup.stop() }
        try await until { setup.isWaiting(for: 50) }
        setup.move(to: 50)
        try await until { setup.clock.pending.isEmpty }
        await pause()
        #expect(setup.notices.isEmpty)
    }
}
