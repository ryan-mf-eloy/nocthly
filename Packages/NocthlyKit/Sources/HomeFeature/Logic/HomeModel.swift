import Foundation
import NocthlyCore
import Observation

/// Loads what Home shows, keeps it fresh while the screen is open, and finds what is typed.
@Observable
final class HomeModel {
    /// What a line below the field does.
    enum Choice: Hashable {
        case ask, open(UUID), note
    }

    private(set) var agenda = HomeAgenda.loading
    private(set) var recents = HomeRecents.loading
    /// Without the parts that change many times a second.
    private(set) var live: LiveMeeting?
    private(set) var meetingLevel: Float = 0
    private(set) var recordingSince: Date?
    private(set) var approval: ApprovalRequest?
    /// Of the service or the part of the Mac that the approval reaches, for `ServiceIcon`.
    private(set) var approvalMark: String?
    /// `nil` until the providers answered.
    private(set) var hasAI: Bool?
    /// Who a question goes to. `nil` while finding out would start a program.
    private(set) var answerer: BackendID?
    private(set) var isStoppingRecording = false
    private(set) var results: [HomeResult] = []
    /// Where the arrows went. `nil` is the first line.
    private var chosen: Choice?
    var question = ""

    let services: AppServices
    let notch: NotchModel
    let desk: ProjectDesk
    /// The microphone of the line.
    let dictation: FieldDictation
    private let settings: SettingsStore
    private let fixedNow: Date?

    /// - Parameters:
    ///   - dictation: one that stays when the screen goes away.
    ///   - fixedNow: a pretend current time, for snapshots and tests.
    init(services: AppServices, notch: NotchModel, settings: SettingsStore, dictation: FieldDictation? = nil, fixedNow: Date? = nil) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.fixedNow = fixedNow
        desk = services.projectDesk
        self.dictation = dictation ?? FieldDictation(services, settings: settings)
    }

    /// `nil` shows everything.
    var projectID: UUID? { desk.current?.id }

    /// Only told where things of every project are together.
    func project(of item: RecentItem) -> Project? { projectID == nil ? desk.project(item.projectID) : nil }

    /// What is looked for, and where.
    struct Query: Equatable {
        var question: String
        var project: UUID?
    }

    var query: Query { Query(question: question, project: projectID) }

    /// The time to show, given the one a timeline proposes.
    func now(_ proposed: Date = Date()) -> Date { fixedNow ?? proposed }

    func focus(at proposed: Date) -> HomeFocus {
        HomeFocus.now(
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
        if let chosen = settings.settings.ai.models[.assistant] {
            answerer = chosen.backend
            hasAI = true
            return
        }
        if await firstReady({ !$0.usesSubscription }) != nil {
            // An agent would answer before a key or this Mac, but only a question is worth asking them.
            hasAI = true
        } else {
            answerer = await firstReady(\.usesSubscription)
            if !Task.isCancelled { hasAI = answerer != nil }
        }
    }

    /// Who answers, once there is a question.
    func findAnswerer() async {
        guard hasAI == true, answerer == nil else { return }
        let agent = await firstReady(\.usesSubscription)
        let found = if let agent { agent } else { await firstReady { !$0.usesSubscription } }
        if !Task.isCancelled { answerer = found }
    }

    /// Asks one by one, in the order in which they are preferred.
    private func firstReady(_ isWanted: (BackendID) -> Bool) async -> BackendID? {
        for backend in services.backends where isWanted(backend.id) {
            if await backend.availability().isReady { return backend.id }
        }
        return nil
    }

    private func watchMeeting() async {
        for await meeting in services.meetingControl.live() {
            let level = meeting?.status == .listening ? meeting?.levels.values.max() ?? 0 : 0
            if meetingLevel != level { meetingLevel = level }
            var steady = meeting
            steady?.levels = [:]
            steady?.volatile = [:]
            steady?.continued = [:]
            guard live != steady else { continue }
            let isAnother = live?.record.meeting.id != steady?.record.meeting.id
            live = steady
            // A meeting has its own place while it runs, and joins the recent items afterwards.
            if isAnother { await loadRecents() }
        }
    }

    private func watchRecording() async {
        for await state in services.capture.recordingState() {
            if case .recording(let start) = state { recordingSince = start } else { recordingSince = nil }
            isStoppingRecording = state == .finishing
        }
    }

    private func watchApprovals() async {
        for await requests in services.approvals.pending() {
            approvalMark = if let first = requests.first { await mark(of: first.tool) } else { nil }
            approval = requests.first
        }
    }

    /// A connection can have any name, and what belongs to the Mac has a symbol instead of a mark.
    private func mark(of tool: ToolDescriptor) async -> String? {
        if case .connection(let id, _) = tool.origin {
            return await services.connections.currentStates().first { $0.id == id }?.config.catalogID
        }
        return switch tool.name.prefix(while: { $0 != "_" }) {
        case "notes": "notes"
        case "reminder": "reminders"
        case "screen": "captures"
        default: nil
        }
    }

    /// What comes next and what was touched lately are of the project in use.
    func followProject() async {
        async let recents: Void = loadRecents()
        async let agenda: Void = loadAgenda()
        _ = await (recents, agenda)
    }

    /// Listens first, here and below, so a change made during the first reading is not missed.
    private func watchAgenda() async {
        let changes = services.calendar.changes()
        await loadAgenda()
        for await _ in changes { await loadAgenda() }
    }

    func loadAgenda() async {
        let status = await services.calendarAccess()
        guard status == .granted || status == .unknown else {
            agenda = .needsPermission(canAsk: status == .notDetermined)
            return
        }
        do {
            let start = now(), project = projectID
            let events = try await services.calendar.events(from: start, to: start.addingTimeInterval(HomeAgenda.horizon))
            let shown = await services.meetingControl.events(events, in: project)
            // Another one may have been chosen meanwhile, and its own reading is on the way.
            if project == projectID { agenda = .events(shown) }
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
        let limit = HomeRecents.limit, project = projectID
        // One more meeting than shown: the one being assisted is left out.
        async let notes = try? services.notes.notes(in: project).map { RecentItem($0) }
        async let conversations = try? services.conversations.conversations(in: project, limit: limit).map { RecentItem($0) }
        async let meetings = try? services.meetings.meetings(in: project, limit: limit + 1).map { RecentItem($0) }
        // Captures belong to no project.
        async let captures = project == nil ? try? services.captures.captures(limit: limit).map { RecentItem($0) } : []
        let loaded = await [notes, conversations, meetings, captures]
        guard !Task.isCancelled, project == projectID else { return }
        let groups = loaded.compactMap(\.self)
        // What could be read is still worth showing.
        recents = groups.isEmpty ? .failed : .items(RecentItem.merged(groups, limit: limit, leavingOut: live?.record.meeting.id))
    }

    // MARK: Finding

    var isTyping: Bool { !question.allSatisfy(\.isWhitespace) }

    /// The lines below the field, in order.
    var choices: [Choice] { (hasAI == false ? [] : [.ask]) + results.map { .open($0.id) } + [.note] }

    /// What Return does.
    var choice: Choice { chosen.flatMap { choices.contains($0) ? $0 : nil } ?? choices[0] }

    func moveChoice(by step: Int) {
        let choices = choices, current = choices.firstIndex(of: choice) ?? 0
        chosen = choices[min(max(current + step, 0), choices.count - 1)]
    }

    /// Looks for the words in everything the person has, or has in the project.
    func search() async {
        let query = question.trimmingCharacters(in: .whitespacesAndNewlines), words = HomeSearch.words(in: query)
        chosen = nil
        // One letter is in everything.
        guard query.count > 1 else {
            results = []
            return
        }
        let limit = HomeSearch.limit, reach = HomeSearch.reach, project = projectID
        async let notes = try? services.notes.search(query, in: project, limit: limit)
        async let conversations = try? services.conversations.conversations(in: project, limit: reach)
        async let meetings = try? services.meetings.meetings(in: project, limit: reach)
        async let lines = try? services.meetings.search(query, in: project, limit: limit)
        async let captures = project == nil ? try? services.captures.captures(limit: reach) : []
        let found = await Self.results(
            for: words, notes: notes ?? [], conversations: conversations ?? [], meetings: meetings ?? [], lines: lines ?? [],
            captures: captures ?? [], leavingOut: live?.record.meeting.id
        )
        if !Task.isCancelled { results = found }
    }

    /// Away from the main thread: the text of a few hundred pictures takes a moment.
    @concurrent
    private nonisolated static func results(
        for words: [String], notes: [NoteSearchHit], conversations: [Conversation], meetings: [Meeting],
        lines: [(meeting: Meeting, segment: TranscriptSegment)], captures: [CaptureItem], leavingOut hidden: UUID?
    ) async -> [HomeResult] {
        var found = notes.map { hit in
            // The index finds words in ways of its own, so what it found stays even where the words are not seen.
            HomeSearch.result(RecentItem(hit.note), text: hit.snippet, words: words)
                ?? HomeResult(item: RecentItem(hit.note), excerpt: HomeSearch.excerpt(of: hit.snippet, around: words[0]))
        }
        found += conversations.compactMap { HomeSearch.result(RecentItem($0), words: words) }
        found += meetings.compactMap { HomeSearch.result(RecentItem($0), words: words) }
        found += lines.map { HomeResult(item: RecentItem($0.meeting), excerpt: HomeSearch.excerpt(of: $0.segment.text, around: words[0])) }
        found += captures.compactMap { HomeSearch.result(RecentItem($0), text: $0.recognizedText, words: words) }
        return HomeSearch.best(found.filter { $0.id != hidden })
    }

    // MARK: Actions

    func ask() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        question = ""
        services.handoff.ask(AssistantDraft(text: text, context: AssistantContext(projectID: projectID), sendsNow: true), in: notch)
        // What was written is on its way: the keys go back to the app in front.
        notch.returnKeyboard()
    }

    func clear() {
        question = ""
        results = []
        chosen = nil
    }

    func perform(_ choice: Choice) async throws {
        switch choice {
        case .ask: ask()
        case .note: try await createNote()
        case .open(let id):
            guard let result = results.first(where: { $0.id == id }) else { return }
            dictation.forget()
            open(result.item.route)
        }
    }

    /// The caret comes to the field.
    func write() { notch.write(in: .home) }

    /// The assistant's field has room for pictures; Home's does not.
    func ask(withImage png: Data) {
        let context = AssistantContext(images: [ImageAttachment(data: png, mimeType: "image/png")], projectID: projectID)
        services.handoff.ask(AssistantDraft(text: question, context: context), in: notch)
        question = ""
    }

    func ask(withFiles files: [URL]) {
        services.handoff.ask(AssistantDraft(text: question, context: AssistantContext(projectID: projectID), files: files), in: notch)
        question = ""
    }

    func open(_ route: NotchRoute) { notch.send(.open(route)) }

    func join(_ url: URL) {
        services.system.open(url)
        notch.send(.close)
    }

    /// Starts with what is in the field.
    /// - Returns: the new note's id, once it exists.
    @discardableResult
    func createNote() async throws -> UUID {
        let body = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = Note(body: body, createdAt: now(), updatedAt: now(), projectID: projectID)
        try await services.notes.save(note)
        // The note does not wait for the calendar.
        Task { [services] in
            guard await services.calendarAccess() == .granted, let event = await services.calendar.meetingNow(note.createdAt),
                  let stored = try? await services.notes.note(id: note.id), stored.event == nil
            else { return }
            try? await services.notes.link(note.id, to: LinkedEvent(event))
        }
        clear()
        notch.write(in: .notes(note: note.id))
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

    /// Whoever started it keeps the video and tells where it went. The longer it is the longer that takes, and by then
    /// the person may have closed the panel, or hidden everything.
    func stopRecording() { services.system.beginRecording() }

    func allowCalendar(canAsk: Bool) async {
        if canAsk {
            _ = await services.permissions.request(.calendar)
            await loadAgenda()
        } else {
            await services.permissions.openSettings(for: .calendar)
        }
    }
}
