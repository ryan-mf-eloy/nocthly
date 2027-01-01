import Foundation
import NocthlyCore
import Observation

/// The days that are in sight, what is in them and what was picked there.
@Observable
final class AgendaModel {
    private(set) var view: AgendaView
    /// The day being looked at. The view is made around it.
    private(set) var day: Date
    private(set) var events: [CalendarEvent] = []
    /// Nothing is known yet of these days.
    private(set) var isLoading = false
    private(set) var selected: AgendaItem.ID?
    /// Grows going ahead and shrinks going back, so that the pages move the right way.
    private(set) var depth = 0

    /// What was read, so that going back shows it at once. It is read again anyway.
    @ObservationIgnored private var kept: [(span: AgendaSpan, events: [CalendarEvent])] = []
    private static let keptLimit = 12
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let clock: MeetingsClock

    init(services: AppServices, settings: SettingsStore, clock: MeetingsClock) {
        self.services = services
        self.settings = settings
        self.clock = clock
        view = settings.settings.meetings.agenda
        day = clock.calendar.startOfDay(for: clock.now())
    }

    /// `nil` in the list of what comes next.
    var span: AgendaSpan? { AgendaSpan(view, around: day, calendar: clock.calendar) }

    var isAtToday: Bool { span?.contains(clock.now()) ?? true }

    // MARK: Going around

    func show(_ view: AgendaView) {
        guard view != self.view else { return }
        // From the month of today, the week to look at is this one.
        if isAtToday { day = clock.calendar.startOfDay(for: clock.now()) }
        self.view = view
        settings.settings.meetings.agenda = view
        arrive()
    }

    func move(by step: Int) {
        guard let span else { return }
        day = span.moved(by: step, calendar: clock.calendar)
        depth += step
        arrive()
    }

    func goToToday() {
        let today = clock.calendar.startOfDay(for: clock.now())
        guard !isAtToday else { return }
        depth += today > day ? 1 : -1
        day = today
        arrive()
    }

    /// From the week or the month to one of its days.
    func open(_ day: Date) {
        self.day = clock.calendar.startOfDay(for: day)
        view = .day
        settings.settings.meetings.agenda = .day
        depth += 1
        arrive()
    }

    func select(_ item: AgendaItem) { selected = selected == item.id ? nil : item.id }

    private func arrive() {
        selected = nil
        guard let span else { return }
        // A day of a week that was read is known already.
        let known = kept.first { $0.span == span } ?? kept.first { $0.span.start <= span.start && $0.span.end >= span.end }
        events = known?.events ?? []
        isLoading = known == nil
    }

    // MARK: Reading

    /// Runs while these days are on the screen.
    func follow(in project: UUID?) async {
        guard span != nil else { return }
        let changes = services.calendar.changes()
        await load(in: project)
        for await _ in changes { await load(in: project) }
    }

    func load(in project: UUID?) async {
        guard let span else { return }
        // Without access the calendar is simply empty, and the screen says why.
        let all = (try? await services.calendar.events(from: span.start, to: span.end)) ?? []
        let found = await services.meetingControl.events(all, in: project)
        // Other days, or another project, may be in sight by now.
        guard !Task.isCancelled, span == self.span else { return }
        kept.removeAll { $0.span == span }
        kept.append((span, found))
        if kept.count > Self.keptLimit { kept.removeFirst() }
        if found != events { events = found }
        isLoading = false
    }

    /// Another project is in use: nothing of what was read is of it.
    func forget() {
        kept = []
        arrive()
    }

    func items(with meetings: [Meeting]) -> [AgendaItem] {
        guard let span else { return [] }
        let items = AgendaItem.all(events, meetings: meetings.filter { $0.startedAt < span.end && ($0.endedAt ?? $0.startedAt) >= span.start })
        return items.filter { $0.touches(span.start, span.end) }
    }
}
