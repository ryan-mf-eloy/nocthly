import Foundation
import NocthlyCore
import Observation

/// What is ahead, what was said before and the search over it.
@Observable
final class MeetingListModel {
    enum Phase: Hashable {
        case loading, loaded
        case failed(String)
    }

    private(set) var phase = Phase.loading
    private(set) var days: [MeetingDay] = []
    private(set) var events: [CalendarEvent] = []
    private(set) var calendarAccess: PermissionStatus?
    private(set) var detected: DetectedMeeting?
    var query = ""
    /// `nil` while nothing is being searched.
    private(set) var results: [MeetingSearchResult]?
    private(set) var selection: UUID?

    @ObservationIgnored private var meetings: [Meeting] = []
    @ObservationIgnored private var hidden: Set<UUID> = []
    @ObservationIgnored private var liveID: UUID?
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let clock: MeetingsClock

    private static let limit = 1000
    private static let hitLimit = 80
    static let typingPause: Duration = .milliseconds(160)

    init(services: AppServices, clock: MeetingsClock) {
        self.services = services
        self.clock = clock
    }

    var isEmpty: Bool { phase == .loaded && days.isEmpty }

    // MARK: Following

    func followMeetings() async {
        await loadMeetings()
        for await _ in services.meetings.changes() { await loadMeetings() }
    }

    func followCalendar() async {
        await loadAgenda()
        for await _ in services.calendar.changes() { await loadAgenda() }
    }

    func followCalls() async {
        for await call in services.meetingControl.detected() where call != detected { detected = call }
    }

    func loadMeetings() async {
        do {
            meetings = try await services.meetings.meetings(limit: Self.limit)
            phase = .loaded
            arrange()
        } catch {
            if meetings.isEmpty { phase = .failed(error.localizedDescription) }
        }
    }

    func loadAgenda() async {
        calendarAccess = await services.permissions.status(of: .calendar)
        let interval = AgendaDay.interval(clock: clock)
        // Without access the calendar is simply empty, and the column says why.
        let events = (try? await services.calendar.events(from: interval.start, to: interval.end)) ?? []
        if events != self.events { self.events = events }
    }

    func allowCalendar() async {
        if calendarAccess == .denied {
            await services.permissions.openSettings(for: .calendar)
        } else {
            _ = await services.permissions.request(.calendar)
        }
        await loadAgenda()
    }

    /// Leaves out what is being deleted and the meeting going on, which has a card of its own.
    func leaveOut(hidden: Set<UUID>, live: UUID?) {
        guard hidden != self.hidden || live != liveID else { return }
        self.hidden = hidden
        liveID = live
        arrange()
        if let results { self.results = results.filter { isShown($0.meeting) } }
    }

    private func isShown(_ meeting: Meeting) -> Bool { !hidden.contains(meeting.id) && meeting.id != liveID }

    private func arrange() {
        let days = MeetingDay.group(meetings.filter(isShown), clock: clock)
        if days != self.days { self.days = days }
        keepSelection()
    }

    // MARK: Search

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Called again for every change of the query; the previous call is cancelled.
    func search() async {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            results = nil
            selection = nil
            return
        }
        if results != nil { try? await Task.sleep(for: Self.typingPause) }
        guard !Task.isCancelled else { return }
        // Titles still answer when the transcripts cannot be read.
        let hits = (try? await services.meetings.search(query, limit: Self.hitLimit)) ?? []
        guard !Task.isCancelled else { return }
        results = MeetingSearchResult.merge(
            query: query, meetings: meetings.filter(isShown), hits: hits.filter { isShown($0.meeting) }
        )
        selection = results?.first?.id
    }

    // MARK: Keyboard

    private var visibleIDs: [UUID] { results?.map(\.id) ?? days.flatMap { $0.meetings.map(\.id) } }

    func moveSelection(by step: Int) {
        let ids = visibleIDs
        guard !ids.isEmpty else { return }
        guard let current = selection.flatMap({ ids.firstIndex(of: $0) }) else {
            selection = step > 0 ? ids.first : ids.last
            return
        }
        selection = ids[min(max(current + step, 0), ids.count - 1)]
    }

    private func keepSelection() {
        if let selection, !visibleIDs.contains(selection) { self.selection = nil }
    }
}
