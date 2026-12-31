import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import HomeFeature

private let now = DemoData.now

private func event(_ id: String, _ start: TimeInterval, _ minutes: Double = 30, allDay: Bool = false) -> CalendarEvent {
    CalendarEvent(
        id: id, title: id, start: now.addingTimeInterval(start * 60), end: now.addingTimeInterval((start + minutes) * 60), isAllDay: allDay
    )
}

struct HomeAgendaTests {
    @Test func skipsWhatEndedAndAllDayEvents() {
        let events = [event("past", -60), event("holiday", -300, 1440, allDay: true), event("later", 90), event("soon", 20)]
        #expect(HomeAgenda.next(in: events, now: now)?.id == "soon")
        #expect(HomeAgenda.next(in: [events[0], events[1]], now: now) == nil)
    }

    @Test func keepsAnEventThatJustStarted() {
        #expect(HomeAgenda.next(in: [event("started", -5), event("next", 25)], now: now)?.id == "started")
    }

    @Test func movesOnWhenTheNextOneIsClose() {
        #expect(HomeAgenda.next(in: [event("old", -40, 60), event("next", 20)], now: now)?.id == "next")
        #expect(HomeAgenda.next(in: [event("old", -40, 60), event("far", 120)], now: now)?.id == "old")
    }
}

struct HomeTimeTests {
    let time = HomeTime(now: now, locale: Locale(identifier: "en_GB"), calendar: {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt
        return calendar
    }())

    @Test func saysHowLongUntilAnEvent() {
        #expect(time.wait(for: event("a", 18)) == L("em 18 min", "in 18 min"))
        #expect(time.wait(for: event("a", 0.2)) == L("em 1 min", "in 1 min"))
        #expect(time.wait(for: event("a", 60)) == L("em 1 h", "in 1 h"))
        #expect(time.wait(for: event("a", 78)) == L("em 1 h 18", "in 1 h 18"))
        #expect(time.wait(for: event("a", 65)) == L("em 1 h 05", "in 1 h 05"))
        #expect(time.wait(for: event("a", 200)) == L("em 3 h", "in 3 h"))
        #expect(time.wait(for: event("a", -10)) == L("agora, até 11:02", "now, until 11:02"))
        #expect(time.wait(for: event("a", 24 * 60)) == L("amanhã", "tomorrow"))
        #expect(time.wait(for: event("a", 48 * 60)) == "Sunday")
    }

    @Test func theHourStandsAloneWhereTheClockHasTwelve() {
        #expect(time.hour(of: now) == ("10:42", nil))
        var american = time
        american.locale = Locale(identifier: "en_US")
        #expect(american.hour(of: now) == ("10:42", "AM"))
        #expect(american.hour(of: now.addingTimeInterval(6 * 3600)) == ("4:42", "PM"))
    }

    @Test func theDayIsAsPeopleSayIt() {
        var brazilian = time
        brazilian.locale = Locale(identifier: "pt-BR")
        #expect(brazilian.today == "sexta, 15 de janeiro")
    }

    @Test func joiningOpensTenMinutesBefore() {
        #expect(time.isJoinable(event("a", 10)))
        #expect(!time.isJoinable(event("a", 11)))
        #expect(time.isJoinable(event("a", -29)))
        #expect(!time.isJoinable(event("a", -31)))
    }

    @Test func describesAge() {
        func age(_ hours: Double) -> String { time.age(of: now.addingTimeInterval(-hours * 3600)) }
        #expect(age(0.005) == L("agora", "just now"))
        #expect(age(0.026) == L("há 1 min", "1 min ago"))
        #expect(age(3) == L("há 3 h", "3 h ago"))
        #expect(age(26) == L("ontem", "yesterday"))
        #expect(age(72) == "Tuesday")
        #expect(age(288) == "3 Jan")
    }

    @Test func countsUp() {
        #expect(time.elapsed(since: now.addingTimeInterval(-258)) == "4:18")
        #expect(time.elapsed(since: now.addingTimeInterval(-3723)) == "1:02:03")
        #expect(time.elapsed(since: now.addingTimeInterval(30)) == "0:00")
    }
}

struct HomeFocusTests {
    private func focus(
        approval: ApprovalRequest? = nil, live: LiveMeeting? = nil, recording: Date? = nil, activities: [LiveActivity] = [],
        agenda: HomeAgenda = .events(DemoData.events)
    ) -> String {
        HomeFocus.now(approval: approval, live: live, recordingSince: recording, activities: activities, agenda: agenda, now: now).id
    }

    @Test func oneThingTheMostUrgent() {
        let working = LiveActivity.agentWorking(conversation: DemoData.conversationID, label: "x")
        #expect(focus(approval: DemoData.approval, live: DemoData.live, recording: now, activities: [working]) == "approval")
        #expect(focus(live: DemoData.live, recording: now, activities: [working]) == "meeting")
        #expect(focus(recording: now, activities: [working]) == "recording")
        #expect(focus(activities: [working]) == "working")
        #expect(focus() == "event-e1")
        #expect(focus(agenda: .events([])) == "agenda")
        #expect(focus(live: DemoData.live, agenda: .needsPermission(canAsk: true)) == "meeting")
    }
}

struct CallServiceTests {
    @Test(arguments: [
        ("https://us02web.zoom.us/j/1", "zoom"), ("https://meet.google.com/abc", "google-meet"), ("https://teams.microsoft.com/l/x", "teams"),
        ("https://app.slack.com/huddle/T1/C1", "slack"),
    ])
    func isToldByTheLink(link: String, id: String) throws {
        #expect(CallService(link: try #require(URL(string: link)))?.id == id)
    }

    @Test func aNameInsideAnotherHostIsNotIt() throws {
        #expect(CallService(link: try #require(URL(string: "https://zoom.us.example.com/j/1"))) == nil)
        #expect(CallService(link: try #require(URL(string: "https://notzoom.us/j/1"))) == nil)
    }
}

struct HomeSearchTests {
    private func item(_ title: String, age: Double = 0) -> RecentItem {
        RecentItem(Note(body: "# \(title)", updatedAt: now.addingTimeInterval(-age)))
    }

    @Test func everyWordHasToBeSomewhere() {
        let item = item("Checklist de lançamento")
        #expect(HomeSearch.result(item, words: ["LANCA", "check"])?.excerpt == nil)
        #expect(HomeSearch.result(item, words: ["LANCA", "check"]) != nil)
        #expect(HomeSearch.result(item, words: ["lança", "vídeo"]) == nil)
        #expect(HomeSearch.result(item, text: "Gravar o video na quinta", words: ["lança", "vídeo"])?.excerpt == "Gravar o video na quinta")
        #expect(HomeSearch.result(item, words: []) == nil)
    }

    @Test func titlesComeFirstAndEachThingOnce() {
        let old = item("a", age: 100), new = item("b", age: 10), text = item("c")
        let found = HomeSearch.best([
            HomeResult(item: text, excerpt: "x"), HomeResult(item: old), HomeResult(item: new), HomeResult(item: new, excerpt: "y"),
        ])
        #expect(found.map(\.id) == [new.id, old.id, text.id])
        #expect(found[0].excerpt == nil)
    }

    @Test func theExcerptStartsNearTheWord() {
        let text = String(repeating: "palavra ", count: 20) + "alvo e o resto"
        let excerpt = HomeSearch.excerpt(of: text, around: "alvo")
        #expect(excerpt.hasPrefix("…palavra"))
        #expect(excerpt.contains("alvo e o resto"))
        #expect(excerpt.count < 60)
    }

    @Test func whatStandsOutDoesNotOverlap() {
        let text = "Lançamento do lança-perfume"
        #expect(HomeSearch.ranges(of: ["lançamento", "lança", "perfume"], in: text).map { String(text[$0]) } == ["Lançamento", "perfume"])
    }
}

@MainActor
struct HomeModelTests {
    let notch = NotchModel()
    let settings = SettingsStore(fileURL: nil)

    private func model(_ services: AppServices) -> HomeModel {
        HomeModel(services: services, notch: notch, settings: settings, fixedNow: now)
    }

    private func wait(until condition: () -> Bool) async {
        for _ in 0..<5_000 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func asksInANewConversation() {
        let services = AppServices.demo()
        let model = model(services)
        model.question = "  What is next?  "
        model.ask()
        #expect(services.handoff.draft == AssistantDraft(text: "What is next?", sendsNow: true))
        #expect(notch.state.phase == .expanded(.assistant(conversation: nil)))
        #expect(model.question.isEmpty)
    }

    @Test func askingGivesTheKeyboardBack() {
        let model = model(.demo())
        notch.write(in: .home)
        #expect(notch.hasKeyboard)
        model.question = "What is next?"
        model.ask()
        #expect(!notch.hasKeyboard)
    }

    @Test func doesNotAskNothing() {
        let services = AppServices.demo()
        let model = model(services)
        model.question = " \n"
        model.ask()
        #expect(services.handoff.draft == nil)
        #expect(!notch.state.isExpanded)
    }

    @Test func aPastedImageGoesToTheAssistantWithoutSending() {
        let services = AppServices.demo()
        let model = model(services)
        model.question = "And this?"
        model.ask(withImage: Data([1]))
        #expect(services.handoff.draft?.sendsNow == false)
        #expect(services.handoff.draft?.text == "And this?")
        #expect(services.handoff.draft?.context.images.count == 1)
    }

    @Test func recentsMixEverythingNewestFirst() async {
        let model = model(.demo())
        await model.loadRecents()
        guard case .items(let items) = model.recents else {
            Issue.record("not loaded")
            return
        }
        #expect(items.count == HomeRecents.limit)
        #expect(items.map(\.date) == items.map(\.date).sorted(by: >))
        #expect(Set(items.map(\.kindName)).count > 1)
    }

    @Test func recentsFollowChanges() async {
        let services = AppServices.demo(isEmpty: true)
        let model = model(services)
        let task = Task { await model.run() }
        await wait { model.recents == .items([]) }
        try? await services.notes.save(Note(body: "# New", updatedAt: now))
        await wait { model.recents != .items([]) }
        task.cancel()
        guard case .items(let items) = model.recents else {
            Issue.record("not loaded")
            return
        }
        #expect(items.first?.title == "New")
    }

    @Test func theRunningMeetingIsNotAlsoARecentItem() async {
        let services = AppServices.demo()
        let model = model(services)
        let task = Task { await model.run() }
        func recent() -> [UUID] { if case .items(let items) = model.recents { items.map(\.id) } else { [] } }
        await wait { model.live != nil && !recent().isEmpty && !recent().contains(DemoData.meetingID) }
        #expect(!recent().contains(DemoData.meetingID))
        #expect(model.meetingLevel == 0.62)
        #expect(model.live?.levels.isEmpty == true)
        await services.meetingControl.stop()
        await wait { model.live == nil }
        #expect(model.meetingLevel == 0)
        task.cancel()
    }

    @Test func anApprovalHasTheMarkOfWhereItGoes() async {
        let services = AppServices.demo()
        let states = await services.connections.currentStates()
        guard var slack = states.first(where: { $0.id == DemoData.slackID })?.config else {
            Issue.record("no Slack")
            return
        }
        slack.name = "Work"
        try? await services.connections.save(slack, secret: nil)
        let model = model(services)
        let task = Task { await model.run() }
        var request = DemoData.approval
        request.destination = slack.name
        let first = request
        let asking = Task { await services.approvals.decide(first) }
        await wait { model.approval != nil }
        #expect(model.approvalMark == "slack")
        services.approvals.resolve(id: request.id, with: .deny)
        _ = await asking.value
        await wait { model.approval == nil }

        request.tool = ToolDescriptor(name: "reminder_create", title: "", description: "", inputSchema: nil, access: .write)
        let asked = request
        let askingAgain = Task { await services.approvals.decide(asked) }
        await wait { model.approval != nil }
        #expect(model.approvalMark == "reminders")
        services.approvals.resolve(id: request.id, with: .deny)
        _ = await askingAgain.value
        task.cancel()
    }

    @Test func findsAcrossEverything() async {
        let services = AppServices.demo()
        let model = model(services)
        model.question = L("lança", "launch")
        await model.search()
        let kinds = Set(model.results.map(\.item.kindName))
        #expect(kinds.isSuperset(of: [L("Nota", "Note"), L("Conversa", "Conversation"), L("Reunião", "Meeting")]))
        #expect(model.results.count == Set(model.results.map(\.id)).count)
        // The home-typing picture is made for three.
        #expect(model.results.count == 3)
        model.question = "x"
        await model.search()
        #expect(model.results.isEmpty)
    }

    @Test func theArrowsWalkTheLinesAndReturnDoesTheOneInUse() async throws {
        let model = model(.demo())
        model.question = L("lança", "launch")
        await model.search()
        #expect(model.choice == .ask)
        model.moveChoice(by: -1)
        #expect(model.choice == .ask)
        model.moveChoice(by: 1)
        #expect(model.choice == .open(model.results[0].id))
        try await model.perform(model.choice)
        #expect(notch.state.route == model.results[0].item.route)
        model.moveChoice(by: 9)
        #expect(model.choice == .note)
        // What is typed next starts over.
        model.question += "m"
        await model.search()
        #expect(model.choice == .ask)
    }

    @Test func withoutAnAIThereIsStillFindingAndTakingNotes() async throws {
        var services = AppServices.demo()
        services.backends = [DemoBackend(id: .anthropicAPI, state: .needsKey)]
        let model = model(services)
        let task = Task { await model.run() }
        await wait { model.hasAI != nil }
        task.cancel()
        model.question = L("lança", "launch")
        await model.search()
        #expect(!model.choices.contains(.ask))
        #expect(model.choice == .open(model.results[0].id))
        model.question = "Buy milk"
        await model.search()
        try await model.perform(model.choice)
        let route = notch.state.route
        guard case .notes(let id?) = route else {
            Issue.record("no note")
            return
        }
        #expect(try await services.notes.note(id: id)?.body == "Buy milk")
        #expect(model.question.isEmpty)
        #expect(notch.hasKeyboard)
    }

    @Test func agentsAreOnlyAskedOnceThereIsAQuestion() async {
        var services = AppServices.demo()
        services.backends = [
            DemoBackend(id: .openAIAPI, state: .needsKey), DemoBackend(id: .codexCLI, state: .ready(detail: nil)),
            DemoBackend(id: .appleOnDevice, state: .ready(detail: nil)),
        ]
        let model = model(services)
        let task = Task { await model.run() }
        await wait { model.hasAI != nil }
        task.cancel()
        #expect(model.hasAI == true)
        #expect(model.answerer == nil)
        await model.findAnswerer()
        #expect(model.answerer == .codexCLI)
    }

    /// A subscription answers before a key does, so the name of the key's service would be wrong.
    @Test func aKeyIsNotNamedWhileAnAgentMayAnswerFirst() async {
        var services = AppServices.demo()
        services.backends = [DemoBackend(id: .openAIAPI, state: .ready(detail: nil)), DemoBackend(id: .claudeCLI, state: .ready(detail: nil))]
        let model = model(services)
        let task = Task { await model.run() }
        await wait { model.hasAI != nil }
        task.cancel()
        #expect(model.hasAI == true)
        #expect(model.answerer == nil)
        await model.findAnswerer()
        #expect(model.answerer == .claudeCLI)

        services.backends[1] = DemoBackend(id: .claudeCLI, state: .needsLogin(command: ""))
        let other = self.model(services)
        let otherTask = Task { await other.run() }
        await wait { other.hasAI != nil }
        otherTask.cancel()
        await other.findAnswerer()
        #expect(other.answerer == .openAIAPI)
    }

    @Test func noticesWhenNoAIIsReady() async {
        var services = AppServices.demo(isEmpty: true)
        services.backends = [DemoBackend(id: .anthropicAPI, state: .needsKey), DemoBackend(id: .codexCLI, state: .needsLogin(command: ""))]
        let model = model(services)
        let task = Task { await model.run() }
        await wait { model.hasAI != nil }
        task.cancel()
        #expect(model.hasAI == false)
    }

    @Test func aChosenModelIsNotAskedAgain() async {
        settings.settings.ai.models[.assistant] = ModelRef(backend: .claudeCLI, model: "")
        var services = AppServices.demo()
        services.backends = [DemoBackend(id: .claudeCLI, state: .needsLogin(command: ""))]
        let model = model(services)
        let task = Task { await model.run() }
        await wait { model.hasAI != nil }
        task.cancel()
        #expect(model.hasAI == true)
    }

    /// A long recording takes a while to be kept. Home used to wait for it and then opened the panel, even one that had
    /// been closed or hidden with everything else by then.
    @Test(arguments: [NotchState.Event.close, .panic])
    func aRecordingThatStopsDoesNotBringThePanelBack(_ leaving: NotchState.Event) async {
        var services = AppServices.demo()
        let capture = EndingCapture()
        services.capture = capture
        let system = RecordingSystem { capture.states.yield(.finishing) }
        services.system = system
        let model = model(services)
        notch.send(.open(.home))
        let task = Task { await model.run() }
        await wait { model.recordingSince != nil }
        model.stopRecording()
        #expect(system.presses == 1, "the flow that started it keeps the video and tells where it went")
        await wait { model.isStoppingRecording }
        #expect(model.isStoppingRecording && model.recordingSince == nil)

        notch.send(leaving)
        capture.states.yield(.idle)
        await wait { !model.isStoppingRecording }
        task.cancel()
        #expect(!model.isStoppingRecording)
        #expect(notch.state.phase == .disguised)
    }

    @Test func aNewNoteOpens() async throws {
        let services = AppServices.demo(isEmpty: true)
        let id = try await model(services).createNote()
        #expect(try await services.notes.note(id: id) != nil)
        #expect(notch.state.phase == .expanded(.notes(note: id)))
    }

    @Test func aNoteMadeDuringAMeetingIsKeptWithIt() async throws {
        var services = AppServices.demo(isEmpty: true)
        let now = Date()
        services.calendar = DemoCalendar([
            CalendarEvent(id: "a", title: "Weekly", start: now.addingTimeInterval(-86_400), end: now.addingTimeInterval(86_400 * 3650), attendees: ["Marina"]),
        ])
        let id = try await model(services).createNote()
        for _ in 0..<1_000 where try await services.notes.note(id: id)?.event == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(try await services.notes.note(id: id)?.event?.id == "a")
    }

    // MARK: Projects

    private func recent(_ model: HomeModel) -> [RecentItem] { if case .items(let items) = model.recents { items } else { [] } }

    @Test func aProjectInUseIsAllThatHomeShows() async throws {
        let services = AppServices.demo()
        try await services.captures.save(CaptureItem(kind: .screenshot, fileURL: URL(fileURLWithPath: "/a.png"), createdAt: DemoData.now, pixelWidth: 1, pixelHeight: 1))
        await services.projectDesk.reload()
        let model = model(services)
        await model.followProject()
        #expect(recent(model).contains { $0.kindName == L("Captura", "Screenshot") })
        let note = try #require(recent(model).first { $0.projectID == DemoData.launchProjectID })
        #expect(model.project(of: note)?.id == DemoData.launchProjectID)

        services.projectDesk.use(DemoData.clientProjectID)
        await model.followProject()
        #expect(!recent(model).isEmpty && recent(model).allSatisfy { $0.projectID == DemoData.clientProjectID })
        // The whole screen is about it, so no line has to say so.
        #expect(recent(model).allSatisfy { model.project(of: $0) == nil })
        model.question = L("lança", "launch")
        await model.search()
        #expect(model.results.isEmpty)
    }

    /// An account that was signed in to here needs nothing from the Mac.
    @Test func theAgendaIsThereWithoutThePermissionOfTheMac() async {
        struct Nothing: PermissionsService {
            func status(of kind: PermissionKind) -> PermissionStatus { .notDetermined }
            func request(_ kind: PermissionKind) -> PermissionStatus { .denied }
            func openSettings(for kind: PermissionKind) {}
        }
        var services = AppServices.demo()
        services.permissions = Nothing()
        services.calendar = DemoCalendar(DemoData.events, accounts: [DemoData.calendars[0]])
        let locked = model(services)
        await locked.loadAgenda()
        #expect(locked.agenda == .needsPermission(canAsk: true))

        services.calendar = DemoCalendar(DemoData.events, accounts: [DemoData.calendars[1]])
        let model = model(services)
        await model.loadAgenda()
        #expect(model.agenda == .events(DemoData.events))
    }

    @Test func theNextEventIsNotOneOfAnotherProject() async {
        var services = AppServices.demo()
        services.meetingControl = DemoMeetingControl(live: nil, projects: ["e1": DemoData.launchProjectID, "e3": DemoData.clientProjectID])
        await services.projectDesk.reload()
        let model = model(services)
        func shown() async -> [String] {
            await model.loadAgenda()
            return if case .events(let events) = model.agenda { events.map(\.id) } else { [] }
        }
        #expect(await shown() == ["e1", "e2", "e3"])
        services.projectDesk.use(DemoData.clientProjectID)
        // Nobody knows where "e2" belongs, so it is not hidden.
        #expect(await shown() == ["e2", "e3"])
    }

    @Test func whatStartsFromHomeIsBornInTheProject() async throws {
        let services = AppServices.demo()
        await services.projectDesk.reload()
        services.projectDesk.use(DemoData.clientProjectID)
        let model = model(services)
        model.question = "Draft the proposal"
        let id = try await model.createNote()
        #expect(try await services.notes.note(id: id)?.projectID == DemoData.clientProjectID)
        model.question = "What is left?"
        model.ask()
        #expect(services.handoff.take()?.context.projectID == DemoData.clientProjectID)
        model.ask(withImage: Data([1]))
        #expect(services.handoff.take()?.context.projectID == DemoData.clientProjectID)
    }
}

/// A recording in course, whose end the test tells.
private struct EndingCapture: CaptureService {
    let states: AsyncStream<RecordingState>.Continuation
    private let stream: AsyncStream<RecordingState>

    init() {
        (stream, states) = AsyncStream.makeStream()
        states.yield(.recording(startedAt: now))
    }

    func windows() -> [CapturableWindow] { [] }
    func screenshot(_ target: CaptureTarget, showsCursor: Bool) -> Data { Data() }
    func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) {}
    func stopRecording() -> CaptureItem { DemoCapture().stopRecording() }
    func recordingState() -> AsyncStream<RecordingState> { stream }
    func recognizeText(in imageData: Data) -> String { "" }
}

@MainActor
private final class RecordingSystem: SystemActions {
    private(set) var presses = 0
    private let onPress: () -> Void

    init(onPress: @escaping () -> Void) { self.onPress = onPress }

    func beginRecording() {
        presses += 1
        onPress()
    }

    func open(_ url: URL) {}
    func copyToClipboard(_ text: String) {}
    func copyImageToClipboard(_ png: Data) {}
    func pickFolder(prompt: String) async -> URL? { nil }
    func pickImage() async -> URL? { nil }
    func revealInFinder(_ url: URL) {}
    func beginScreenshot() {}
    func setLaunchAtLogin(_ enabled: Bool) throws {}
    func runStealthProbe() async -> StealthStatus { .hidden }
    var stealthStatus: StealthStatus { .hidden }
    func quit() {}
}
