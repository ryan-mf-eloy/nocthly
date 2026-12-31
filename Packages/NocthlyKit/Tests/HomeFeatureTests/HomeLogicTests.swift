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

    @Test func leavesOutTheAssistedMeeting() {
        #expect(HomeAgenda.next(in: [event("assisted", -5), event("next", 90)], now: now, assisted: "assisted")?.id == "next")
    }
}

struct HomeTimeTests {
    let time = HomeTime(now: now, locale: Locale(identifier: "en_GB"), calendar: {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt
        return calendar
    }())

    @Test func saysHowLongUntilAnEvent() {
        #expect(time.summary(of: event("a", 18)).hasSuffix(L("· em 18 min", "· in 18 min")))
        #expect(time.summary(of: event("a", 0.2)).hasSuffix(L("· em 1 min", "· in 1 min")))
        #expect(!time.summary(of: event("a", 200)).contains("·"))
        #expect(time.summary(of: event("a", -10)).hasPrefix(L("Agora, até", "Now, until")))
        #expect(time.summary(of: event("a", 24 * 60)).hasPrefix(L("Amanhã, ", "Tomorrow, ")))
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

struct HomeCardTests {
    private func cards(
        approval: ApprovalRequest? = nil, live: LiveMeeting? = nil, recording: Date? = nil, activities: [LiveActivity] = [],
        agenda: HomeAgenda = .events(DemoData.events)
    ) -> [String] {
        HomeCard.cards(
            approval: approval, live: live, recordingSince: recording, activities: activities, agenda: agenda, now: now
        ).map(\.id)
    }

    @Test func mostUrgentFirstAndNeverMoreThanTwo() {
        let working = LiveActivity.agentWorking(conversation: DemoData.conversationID, label: "x")
        #expect(cards(approval: DemoData.approval, live: DemoData.live, recording: now, activities: [working]) == ["approval", "meeting"])
        #expect(cards(live: DemoData.live, recording: now) == ["meeting", "recording"])
        #expect(cards(live: DemoData.live) == ["meeting", "event-e2"])
        #expect(cards() == ["event-e1"])
    }

    @Test func emptyAgendaOnlyShowsAlone() {
        #expect(cards(agenda: .events([])) == ["agenda"])
        #expect(cards(live: DemoData.live, agenda: .needsPermission(canAsk: true)) == ["meeting"])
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
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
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

    @Test func stoppingARecordingKeepsIt() async throws {
        let services = AppServices.demo()
        let model = model(services)
        try await model.stopRecording()
        let saved = try await services.captures.captures(limit: 5)
        #expect(saved.count == 1)
        #expect(notch.state.route == .captures(capture: saved.first?.id))
    }

    @Test func aNewNoteOpens() async throws {
        let services = AppServices.demo(isEmpty: true)
        let id = try await model(services).createNote()
        #expect(try await services.notes.note(id: id) != nil)
        #expect(notch.state.phase == .expanded(.notes(note: id)))
    }
}
