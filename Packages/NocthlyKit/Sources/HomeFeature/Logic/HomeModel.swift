import Foundation
import NocthlyCore
import Observation

/// Loads what Home shows and keeps it fresh while the screen is open.
@Observable
final class HomeModel {
    private(set) var agenda = HomeAgenda.loading
    private(set) var recents = HomeRecents.loading
    /// Without the parts that change many times a second.
    private(set) var live: LiveMeeting?
    private(set) var meetingLevel: Float = 0
    private(set) var recordingSince: Date?
    private(set) var approval: ApprovalRequest?
    /// `nil` until the providers answered.
    private(set) var hasAI: Bool?
    private(set) var isStoppingRecording = false
    var question = ""

    private let services: AppServices
    private let notch: NotchModel
    private let settings: SettingsStore
    private let fixedNow: Date?

    /// - Parameter fixedNow: a pretend current time, for snapshots and tests.
    init(services: AppServices, notch: NotchModel, settings: SettingsStore, fixedNow: Date? = nil) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.fixedNow = fixedNow
    }

    /// The time to show, given the one a timeline proposes.
    func now(_ proposed: Date = Date()) -> Date { fixedNow ?? proposed }

    func cards(at proposed: Date) -> [HomeCard] {
        HomeCard.cards(
            approval: approval, live: live, recordingSince: recordingSince, activities: notch.state.activities,
            agenda: agenda, now: now(proposed)
        )
    }

    var isAssistantWorking: Bool {
        notch.state.activities.contains { if case .agentWorking = $0 { true } else { false } }
    }

    // MARK: Loading

    /// Runs while the screen is open. Cancelling the task stops everything.
    func run() async {
        await withDiscardingTaskGroup { group in
            group.addTask { await self.checkAI() }
            group.addTask { await self.watchMeeting() }
            group.addTask { await self.watchRecording() }
            group.addTask { await self.watchApprovals() }
            group.addTask { await self.watchAgenda() }
            group.addTask { await self.watchRecents() }
        }
    }

    /// A chosen model counts as ready, so opening the panel does not start command-line agents to ask them.
    private func checkAI() async {
        if settings.settings.ai.models[.assistant] != nil {
            hasAI = true
            return
        }
        for backend in services.backends.sorted(by: { !$0.id.usesSubscription && $1.id.usesSubscription }) {
            if await backend.availability().isReady {
                hasAI = true
                return
            }
        }
        if !Task.isCancelled { hasAI = false }
    }

    private func watchMeeting() async {
        for await meeting in services.meetingControl.live() {
            let level = meeting?.status == .listening ? meeting?.levels.values.max() ?? 0 : 0
            if meetingLevel != level { meetingLevel = level }
            var steady = meeting
            steady?.levels = [:]
            steady?.volatile = [:]
            guard live != steady else { continue }
            let isAnother = live?.record.meeting.id != steady?.record.meeting.id
            live = steady
            // A meeting has its own card while it runs, and joins the recent items afterwards.
            if isAnother { await loadRecents() }
        }
    }

    private func watchRecording() async {
        for await state in services.capture.recordingState() {
            if case .recording(let start) = state { recordingSince = start } else { recordingSince = nil }
        }
    }

    private func watchApprovals() async {
        for await requests in services.approvals.pending() { approval = requests.first }
    }

    /// Listens first, here and below, so a change made during the first reading is not missed.
    private func watchAgenda() async {
        let changes = services.calendar.changes()
        await loadAgenda()
        for await _ in changes { await loadAgenda() }
    }

    func loadAgenda() async {
        let status = await services.permissions.status(of: .calendar)
        guard status == .granted || status == .unknown else {
            agenda = .needsPermission(canAsk: status == .notDetermined)
            return
        }
        do {
            let start = now()
            agenda = .events(try await services.calendar.events(from: start, to: start.addingTimeInterval(HomeAgenda.horizon)))
        } catch {
            if !Task.isCancelled { agenda = .failed }
        }
    }

    private func watchRecents() async {
        let sources = [services.notes.changes(), services.conversations.changes(), services.meetings.changes(), services.captures.changes()]
        await loadRecents()
        await withDiscardingTaskGroup { group in
            for changes in sources {
                group.addTask { for await _ in changes { await self.loadRecents() } }
            }
        }
    }

    func loadRecents() async {
        let limit = HomeRecents.limit
        // One more meeting than shown: the one being assisted is left out.
        async let notes = try? services.notes.notes().map { RecentItem($0) }
        async let conversations = try? services.conversations.conversations(limit: limit).map { RecentItem($0) }
        async let meetings = try? services.meetings.meetings(limit: limit + 1).map { RecentItem($0) }
        async let captures = try? services.captures.captures(limit: limit).map { RecentItem($0) }
        let loaded = await [notes, conversations, meetings, captures]
        guard !Task.isCancelled else { return }
        let groups = loaded.compactMap(\.self)
        // What could be read is still worth showing.
        recents = groups.isEmpty ? .failed : .items(RecentItem.merged(groups, limit: limit, leavingOut: live?.record.meeting.id))
    }

    // MARK: Actions

    func ask() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        question = ""
        services.handoff.ask(AssistantDraft(text: text, sendsNow: true), in: notch)
    }

    /// The assistant's field has room for pictures; Home's does not.
    func ask(withImage png: Data) {
        let context = AssistantContext(images: [ImageAttachment(data: png, mimeType: "image/png")])
        services.handoff.ask(AssistantDraft(text: question, context: context), in: notch)
        question = ""
    }

    func open(_ route: NotchRoute) { notch.send(.open(route)) }

    func join(_ url: URL) {
        services.system.open(url)
        notch.send(.close)
    }

    /// The new note's id, once it exists.
    @discardableResult
    func createNote() async throws -> UUID {
        let note = Note(createdAt: now(), updatedAt: now())
        try await services.notes.save(note)
        notch.send(.open(.notes(note: note.id)))
        return note.id
    }

    func beginScreenshot() {
        notch.send(.close)
        services.system.beginScreenshot()
    }

    func beginRecording() {
        notch.send(.close)
        services.system.beginRecording()
    }

    func stopRecording() async throws {
        guard !isStoppingRecording else { return }
        isStoppingRecording = true
        defer { isStoppingRecording = false }
        let item = try await services.capture.stopRecording()
        try await services.captures.save(item)
        notch.send(.open(.captures(capture: item.id)))
    }

    func allowCalendar(canAsk: Bool) async {
        if canAsk {
            _ = await services.permissions.request(.calendar)
            await loadAgenda()
        } else {
            await services.permissions.openSettings(for: .calendar)
        }
    }
}
