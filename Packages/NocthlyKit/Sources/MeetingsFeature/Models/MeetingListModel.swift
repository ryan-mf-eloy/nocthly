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
    private(set) var groups: [MeetingGroup] = []
    /// What the lines tell besides the title. Read once a line comes into view, and then for all of them.
    private(set) var facts: [UUID: MeetingDigest] = [:]
    private(set) var events: [CalendarEvent] = []
    private(set) var calendarAccess: PermissionStatus?
    private(set) var detected: CallDetails?
    /// The event picked on the line of the day.
    private var picked: String?
    var query = ""
    /// `nil` while nothing is being searched.
    private(set) var results: [MeetingSearchResult]?
    private(set) var selection: UUID?

    @ObservationIgnored private var meetings: [Meeting] = []
    /// Meetings whose facts are not known, or may be others by now.
    @ObservationIgnored private var unread: Set<UUID> = []
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// Grows when the lines have to be read again.
    private(set) var factsTurn = 0
    @ObservationIgnored private var hidden: Set<UUID> = []
    @ObservationIgnored private var liveID: UUID?
    @ObservationIgnored let projects: ProjectDesk
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let clock: MeetingsClock

    private static let limit = 1000
    private static let hitLimit = 80
    static let typingPause: Duration = .milliseconds(160)

    init(services: AppServices, clock: MeetingsClock) {
        self.services = services
        self.clock = clock
        projects = services.projectDesk
    }

    var projectID: UUID? { projects.current?.id }

    /// Whether the signs of the calendar tell anything: without one, no meeting has an event.
    private(set) var hasLinked = false

    var isEmpty: Bool { phase == .loaded && groups.isEmpty }

    // MARK: Following

    func followMeetings() async {
        // A task may have been ticked in the meeting the person comes back from.
        if !facts.isEmpty {
            unread.formUnion(facts.keys)
            factsTurn += 1
        }
        // Before the first reading, or what changes during it would be missed.
        let changes = services.meetings.changes()
        await loadMeetings()
        for await _ in changes { await loadMeetings() }
    }

    func followCalendar() async {
        let changes = services.calendar.changes()
        await loadAgenda()
        for await _ in changes { await loadAgenda() }
    }

    func followCalls() async {
        for await call in services.meetingControl.detected() {
            var details: CallDetails?
            if let call { details = await services.meetingControl.details(of: call) }
            if details != detected { detected = details }
        }
    }

    func loadMeetings() async {
        do {
            let old = meetings
            meetings = try await services.meetings.meetings(limit: Self.limit)
            let changed = Set(meetings).subtracting(old).map(\.id)
            unread.formUnion(changed)
            if changed.contains(where: { facts[$0] != nil }) { factsTurn += 1 }
            phase = .loaded
            arrange()
        } catch {
            if meetings.isEmpty { phase = .failed(error.localizedDescription) }
        }
    }

    /// The first line that asks reads for all of them: that takes little more than reading for one.
    func loadFacts(of id: UUID) async {
        if unread.contains(id) {
            let ids = unread, previous = reading
            unread = []
            // Apart from the line, which may leave the screen while the others wait.
            reading = Task {
                // In order, or what was read before could replace what was read after.
                await previous?.value
                await readFacts(of: ids)
            }
        }
        await reading?.value
    }

    private func readFacts(of ids: Set<UUID>) async {
        guard let digests = try? await services.meetings.digests(of: Array(ids)) else {
            unread.formUnion(ids)
            return
        }
        // At once, or each line would draw the list again.
        var facts = facts
        for id in ids { facts[id] = digests[id] }
        if facts != self.facts { self.facts = facts }
    }

    func loadAgenda() async {
        calendarAccess = await services.calendarAccess()
        let interval = AgendaDay.interval(clock: clock)
        // Without access the calendar is simply empty, and the screen says why.
        let all = (try? await services.calendar.events(from: interval.start, to: interval.end)) ?? []
        let project = projectID
        let events = await services.meetingControl.events(all, in: project)
        // Another project may be in use by now, and it is being read too.
        guard project == projectID else { return }
        if events != self.events { self.events = events }
    }

    func allowCalendar() async {
        await services.permissionCenter.ask(.calendar)
        await loadAgenda()
    }

    // MARK: The next event

    /// What is left of today, or tomorrow.
    var day: AgendaDay? { AgendaDay.next(events, clock: clock) }

    /// The subject of the screen: what the person picked, or the next meeting.
    func subject(of day: AgendaDay?) -> CalendarEvent? {
        guard let day else { return nil }
        return day.events.first { $0.id == picked } ?? day.subject(at: clock.now())
    }

    var hasPicked: Bool { picked.map { id in events.contains { $0.id == id } } ?? false }
    var needsCalendar: Bool { calendarAccess.map { $0 != .granted } ?? false }

    func pick(_ event: CalendarEvent) { picked = event.id }

    /// Leaves out what is being deleted and the meeting going on, which has a card of its own.
    func leaveOut(hidden: Set<UUID>, live: UUID?) {
        guard hidden != self.hidden || live != liveID else { return }
        self.hidden = hidden
        liveID = live
        arrange()
        if let results { self.results = results.filter { isShown($0.meeting) } }
    }

    /// Another project is in use.
    func followProject() async {
        arrange()
        if let results { self.results = results.filter { isShown($0.meeting) } }
        await loadAgenda()
        await search()
    }

    private func isShown(_ meeting: Meeting) -> Bool {
        !hidden.contains(meeting.id) && meeting.id != liveID && (projectID == nil || meeting.projectID == projectID)
    }

    private func arrange() {
        let groups = MeetingGroup.build(meetings.filter(isShown), clock: clock)
        if groups != self.groups { self.groups = groups }
        let hasLinked = groups.contains { $0.meetings.contains { $0.event != nil } }
        if hasLinked != self.hasLinked { self.hasLinked = hasLinked }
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
        let hits = (try? await services.meetings.search(query, in: projectID, limit: Self.hitLimit)) ?? []
        guard !Task.isCancelled else { return }
        results = MeetingSearchResult.merge(
            query: query, meetings: meetings.filter(isShown), hits: hits.filter { isShown($0.meeting) }
        )
        selection = results?.first?.id
    }

    // MARK: Keyboard

    private var visibleIDs: [UUID] { results?.map(\.id) ?? groups.flatMap { $0.meetings.map(\.id) } }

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
