import Foundation
import MeetingsFeature
import NocthlyCore

/// Says in the closed notch that an event of the calendar is coming, as long before as the person chose. Between two
/// notices there is only one wait, until the next. What moves the plan is heard, never looked for.
final class EventWatch {
    struct Clock {
        var now: @MainActor () -> Date = { Date() }
        /// It goes on while the Mac sleeps, so what passed meanwhile is told as soon as it wakes up.
        var wait: @MainActor (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0), clock: .continuous) }
    }

    /// The same that the home screen asks for, so that the calendars answer both at once.
    private static let horizon: TimeInterval = 48 * 3600

    /// What a notice would meet on the screen.
    private nonisolated enum Moment: Sendable { case free, showsAgenda, busy }

    private let services: AppServices
    private let notch: NotchModel
    private let settings: SettingsStore
    private let clock: Clock
    private let mac: AsyncStream<MacEvent>
    private let signals = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))

    private var notices = EventNotices()
    private var events: [CalendarEvent] = []
    /// `nil` before the first plan.
    private var leads: [Int]?
    private var waiting: Task<Void, Never>?
    private var shown: Set<UUID> = []
    /// Nobody is in front of the screen while it is off or locked.
    private var absences: Set<MacEvent.Absence> = []

    init(
        services: AppServices, notch: NotchModel, settings: SettingsStore, clock: Clock = Clock(), mac: AsyncStream<MacEvent> = MacEvent.stream()
    ) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.clock = clock
        self.mac = mac
    }

    func start() -> [Task<Void, Never>] {
        let signal = signals.continuation
        return [
            Task { [weak self, stream = signals.stream] in
                for await _ in stream { await self?.plan() }
            },
            Task { [changes = services.calendar.changes()] in
                for await _ in changes { signal.yield() }
            },
            Task { [weak self, mac] in
                for await event in mac { self?.take(event) }
            },
            follow({ [settings] in settings.settings.meetings.minutesBefore }) { _ in signal.yield() },
            follow({ [settings] in settings.settings.calendars.hidden }) { _ in signal.yield() },
            follow({ [notch] in Self.moment(notch.state) }) { [weak self] moment in
                // The panel tells more than the notice does, and in a meeting nothing else moves on the screen.
                if moment != .free { self?.withdraw() }
                signal.yield()
            },
        ]
    }

    /// Ends the wait that is running. Whoever has the tasks cancels them.
    func stop() { waiting?.cancel() }

    private func take(_ event: MacEvent) {
        switch event {
        case .timeMoved: break
        case .away(let absence): return _ = absences.insert(absence)
        case .back(let absence): absences.remove(absence)
        }
        signals.continuation.yield()
    }

    private func plan() async {
        waiting?.cancel()
        waiting = nil
        guard !settings.settings.meetings.minutesBefore.isEmpty else { return leads = [] }
        let start = clock.now()
        // Calendars that do not answer now are where they were.
        events = (try? await services.calendar.events(from: start, to: start.addingTimeInterval(Self.horizon))) ?? events
        guard !Task.isCancelled else { return }

        let leads = settings.settings.meetings.minutesBefore, now = clock.now()
        if let known = self.leads {
            // Choosing "30 min" is no reason to hear at once of what begins in 20.
            _ = notices.take(from: events, leads: leads.filter { !known.contains($0) }, now: now)
        }
        self.leads = leads

        // What comes while something else is going on waits for its end, unless the event begins before that.
        var told = notices
        let due = told.take(from: events, leads: leads, now: now)
        // Asked before anything counts as told: the answer takes a moment, and something else may begin in it.
        let joined = due.isEmpty || currentMoment != .free ? nil : await eventOfTheCall()
        guard !Task.isCancelled else { return }
        let moment = currentMoment
        if moment != .busy { notices = told }
        if moment == .free { for event in due where !Self.isSame(event, joined) { show(event, now: now) } }
        guard let next = notices.next(in: events, leads: leads, now: now) else { return }
        waiting = Task { [clock, signal = signals.continuation] in
            do { try await clock.wait(max(0, next.timeIntervalSince(clock.now()))) } catch { return }
            signal.yield()
        }
    }

    private func show(_ event: CalendarEvent, now: Date) {
        let peek = MeetingPeeks.coming(event, in: EventNotices.minutes(until: event, now: now))
        shown.insert(peek.id)
        notch.send(.show(peek))
    }

    private func withdraw() {
        for peek in notch.state.peeks where shown.contains(peek.id) { notch.send(.dismissPeek(id: peek.id)) }
        shown = []
    }

    /// Nobody has to hear of a meeting they are already in.
    private func eventOfTheCall() async -> CalendarEvent? {
        for await call in services.meetingControl.detected() {
            guard let call else { return nil }
            return await services.meetingControl.details(of: call).event
        }
        return nil
    }

    private static func isSame(_ event: CalendarEvent, _ other: CalendarEvent?) -> Bool {
        guard let other, event.start == other.start else { return false }
        return event.id == other.id || (event.uid != nil && event.uid == other.uid)
    }

    private var currentMoment: Moment { absences.isEmpty ? Self.moment(notch.state) : .busy }

    private static func moment(_ state: NotchState) -> Moment {
        if state.isPanicked || state.isGreeting || state.permission != nil { return .busy }
        if state.isExpanded {
            switch state.route {
            case .home, .meetings(meeting: nil): return .showsAgenda
            default: return .busy
            }
        }
        return state.isInMeetingOrRecording ? .busy : .free
    }
}
