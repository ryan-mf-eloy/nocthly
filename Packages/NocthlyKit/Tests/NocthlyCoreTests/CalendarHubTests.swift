import Foundation
import Testing
@testable import NocthlyCore

/// 5 January 2027, 09:00 in the time zone of the test.
private let morning = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 9)) ?? .distantPast

private func at(_ hour: Double) -> Date { morning.addingTimeInterval((hour - 9) * 3600) }

private func event(
    _ title: String, at hour: Double, for hours: Double = 1, uid: String? = nil, in calendar: String, of account: String, reply: EventReply? = nil,
    join: String? = nil, attendees: [String] = [], id: String? = nil
) -> CalendarEvent {
    CalendarEvent(
        id: id ?? "\(calendar):\(title)@\(hour)", title: title, start: at(hour), end: at(hour + hours), attendees: attendees,
        joinURL: join.flatMap(URL.init(string:)), uid: uid, accountID: account, calendarID: "\(account)/\(calendar)", reply: reply
    )
}

/// An account whose answers the test gives, one by one or at once.
private final class Account: CalendarSource {
    struct State {
        var events: Result<[CalendarEvent], any Error>
        var asked: [(start: Date, end: Date, hidden: Set<String>)] = []
        var replies: [(EventReply, String)] = []
        var isHeld = false
        var waiting: [CheckedContinuation<Void, Never>] = []
        var replyFailure: (any Error)?
        var problem: String?
        var calendars: [CalendarAccount.Item] = []
        var made: [(CalendarDraft, String?)] = []
    }

    let id: String
    let freshness: Duration
    let state: MutexBox<State>

    init(_ id: String, _ events: [CalendarEvent] = [], freshness: Duration = .zero) {
        self.id = id
        self.freshness = freshness
        state = MutexBox(State(events: .success(events)))
    }

    var asked: Int { state.withLock { $0.asked.count } }

    func accounts() async -> [CalendarAccount] {
        await pass()
        return [CalendarAccount(id: id, route: .google, name: id, calendars: state.withLock { $0.calendars }, problem: state.withLock { $0.problem })]
    }

    func events(from start: Date, to end: Date, hidden: Set<String>) async throws -> [CalendarEvent] {
        state.withLock { $0.asked.append((start, end, hidden)) }
        await pass()
        return try state.withLock { $0.events }.get()
    }

    func reply(_ reply: EventReply, to event: CalendarEvent) throws {
        try state.withLock {
            if let failure = $0.replyFailure { throw failure }
            $0.replies.append((reply, event.id))
        }
    }

    func create(_ draft: CalendarDraft, in calendarID: String?) async throws -> CalendarEvent {
        await pass()
        state.withLock { $0.made.append((draft, calendarID)) }
        return CalendarEvent(id: "new", title: draft.title, start: draft.start, end: draft.end, accountID: id, calendarID: calendarID)
    }

    /// From now on nothing is answered until `release()`.
    func hold() { state.withLock { $0.isHeld = true } }

    func release() {
        let waiting = state.withLock { state in
            state.isHeld = false
            defer { state.waiting = [] }
            return state.waiting
        }
        for continuation in waiting { continuation.resume() }
    }

    func fail(_ error: any Error) { state.withLock { $0.events = .failure(error) } }
    func answer(_ events: [CalendarEvent]) { state.withLock { $0.events = .success(events) } }

    private func pass() async {
        await withCheckedContinuation { continuation in
            let isHeld = state.withLock { state in
                if state.isHeld { state.waiting.append(continuation) }
                return state.isHeld
            }
            if !isHeld { continuation.resume() }
        }
    }
}

private final class Accounts: CalendarSources {
    let all: MutexBox<[Account]>
    private let broadcaster = ChangeBroadcaster<Void>()
    init(_ all: Account...) { self.all = MutexBox(all) }
    func sources() -> [any CalendarSource] { all.withLock { $0 } }
    func changes() -> AsyncStream<Void> { broadcaster.stream() }
    func change(to accounts: Account...) {
        all.withLock { $0 = accounts }
        broadcaster.send(())
    }
    func change() { broadcaster.send(()) }
}

private struct Broken: LocalizedError { var errorDescription: String? { "broken" } }

private func makeHub(
    mac: Accounts? = nil, own: Accounts = Accounts(), patience: Duration = .seconds(20), hidden: MutexBox<Set<String>> = MutexBox([]),
    now: MutexBox<Date> = MutexBox(at(9))
) -> CalendarHub {
    CalendarHub(
        mac: mac, own: [own], patience: patience, hidden: { hidden.withLock { $0 } }, now: { now.withLock { $0 } }, remind: { _, _, _ in }
    )
}

@Suite struct CreatingTests {
    private let lunch = CalendarDraft(title: "Lunch", start: at(12), end: at(13))
    private let invitation = CalendarDraft(title: "Lunch", start: at(12), end: at(13), guests: ["ana@acme.test"])

    @Test func anEventGoesToTheFirstAccountThatWorks() async throws {
        let mac = Account("mac"), google = Account("google"), outlook = Account("outlook")
        let hub = makeHub(mac: Accounts(mac), own: Accounts(google, outlook))
        #expect(try await hub.create(lunch, in: nil).accountID == "google")
        google.state.withLock { $0.problem = "signed out" }
        #expect(try await hub.create(invitation, in: " ").accountID == "outlook")
        #expect(try await makeHub(mac: Accounts(mac)).create(lunch, in: nil).accountID == "mac")
    }

    @Test func aCalendarIsFoundByItsNameOrItsAccount() async throws {
        let mac = Account("mac"), google = Account("google")
        google.state.withLock { $0.calendars = [.init(id: "google/1", name: "Família", colorHex: "#000000")] }
        let hub = makeHub(mac: Accounts(mac), own: Accounts(google))
        #expect(try await hub.create(lunch, in: "familia").calendarID == "google/1")
        #expect(try await hub.create(lunch, in: "Mac").calendarID == "mac")
        await #expect(throws: CalendarFailure.noSuchCalendar("Gym")) { try await hub.create(lunch, in: "Gym") }
        #expect(google.state.withLock { $0.made.count } == 1)
    }

    /// EventKit makes the event and leaves the guests out, which nobody would notice.
    @Test func theMacInvitesNobody() async throws {
        let mac = Account("mac"), hub = makeHub(mac: Accounts(mac))
        await #expect(throws: CalendarFailure.cannotInvite) { try await hub.create(invitation, in: nil) }
        await #expect(throws: CalendarFailure.cannotInvite) { try await hub.create(invitation, in: "mac") }
        await #expect(throws: CalendarFailure.nowhereToCreate) { try await makeHub().create(lunch, in: nil) }
        #expect(mac.state.withLock { $0.made.isEmpty })
    }

    @Test func theAgendaShowsItRightAway() async throws {
        let google = Account("google", freshness: .seconds(60)), hub = makeHub(own: Accounts(google))
        #expect(try await hub.events(from: at(9), to: at(18)).isEmpty)
        google.answer([event("Lunch", at: 12, in: "home", of: "google")])
        _ = try await hub.create(lunch, in: nil)
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.title) == ["Lunch"])
    }
}

@Suite struct CalendarHubTests {
    @Test func everyAccountIsInTheAgendaInTheOrderOfTime() async throws {
        let mac = Account("mac", [event("Lunch", at: 12, in: "home", of: "mac"), event("Early", at: 7, in: "home", of: "mac")])
        let google = Account("google", [event("Standup", at: 10, in: "work", of: "google")])
        let hub = makeHub(mac: Accounts(mac), own: Accounts(google))
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.title) == ["Standup", "Lunch"])
        // Whole days are asked for, so that the next screen finds them here.
        let asked = try #require(mac.state.withLock { $0.asked.first })
        #expect(asked.start == Calendar.current.startOfDay(for: morning) && asked.end >= at(24))
    }

    @Test func aMeetingInTwoAccountsIsShownOnce() async throws {
        let mac = Account("mac", [
            event("Planning", at: 10, uid: "abc@google.com", in: "work", of: "mac", join: "https://meet.google.com/abc-defg-hij", attendees: ["Theo Brandt"]),
            event("Review", at: 11, uid: "040000008200E00074C5B7101A82E00807EB010500000000AA", in: "work", of: "mac"),
            event("Same name", at: 14, in: "work", of: "mac"),
        ])
        let own = Account("own", [
            event("Planning (moved name)", at: 10, uid: "abc@google.com", in: "main", of: "own", reply: .pending),
            event("Review", at: 11, uid: "040000008200e00074c5b7101a82e0080000000000000000aa", in: "main", of: "own", reply: .accepted),
            event("Same  NAME", at: 14, in: "main", of: "own", reply: .tentative),
        ])
        let events = try await makeHub(mac: Accounts(mac), own: Accounts(own)).events(from: at(9), to: at(18))
        #expect(events.map(\.reply) == [.pending, .accepted, .tentative])
        // The copy that can be answered, with what only the other one knew.
        #expect(events.allSatisfy { $0.accountID == "own" })
        #expect(events[0].attendees == ["Theo Brandt"])
        #expect(events[0].joinURL?.host() == "meet.google.com")
    }

    @Test func twoEventsOfOneCalendarStayTwo() async throws {
        let own = Account("own", [
            event("Focus", at: 10, in: "main", of: "own", id: "1"), event("Focus", at: 10, in: "main", of: "own", id: "2"),
            event("Weekly", at: 11, uid: "w", in: "main", of: "own"), event("Weekly", at: 15, uid: "w", in: "main", of: "own"),
        ])
        #expect(try await makeHub(own: Accounts(own)).events(from: at(9), to: at(18)).count == 4)
    }

    @Test func aHiddenCalendarIsLeftOutAndNotAskedFor() async throws {
        let own = Account("own", [event("Work", at: 10, in: "work", of: "own"), event("Family", at: 11, in: "family", of: "own")])
        let hidden = MutexBox<Set<String>>(["own/family"]), hub = makeHub(own: Accounts(own), hidden: hidden)
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.title) == ["Work"])
        #expect(own.state.withLock { $0.asked.last?.hidden } == ["own/family"])
        hidden.withLock { $0 = [] }
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.title) == ["Work", "Family"])
    }

    /// Shown again while its account is fresh: what was read did not have it.
    @Test func aCalendarShownAgainIsReadAgain() async throws {
        let own = Account("own", [event("Family", at: 11, in: "family", of: "own")], freshness: .seconds(3600))
        let hidden = MutexBox<Set<String>>(["own/family"]), hub = makeHub(own: Accounts(own), hidden: hidden)
        #expect(try await hub.events(from: at(9), to: at(18)).isEmpty)
        hidden.withLock { $0 = [] }
        #expect(try await hub.events(from: at(9), to: at(18)).count == 1)
        // And hiding it needs no new reading.
        hidden.withLock { $0 = ["own/family"] }
        #expect(try await hub.events(from: at(9), to: at(18)).isEmpty)
        #expect(own.asked == 2)
    }

    @Test func oneThatFailsKeepsItsLastAnswerAndTheOthersGoOn() async throws {
        let mac = Account("mac", [event("Lunch", at: 12, in: "home", of: "mac")])
        let own = Account("own", [event("Standup", at: 10, in: "work", of: "own")])
        let hub = makeHub(mac: Accounts(mac), own: Accounts(own))
        #expect(try await hub.events(from: at(9), to: at(18)).count == 2)
        own.fail(Broken())
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.title) == ["Standup", "Lunch"])
        #expect(await hub.accounts().last?.problem == "broken")
        own.answer([])
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.title) == ["Lunch"])
        #expect(await hub.accounts().last?.problem == nil)
    }

    @Test func aFirstFailureIsToldOnlyWhenThereIsNothingElse() async throws {
        let own = Account("own")
        own.fail(Broken())
        await #expect(throws: Broken.self) { try await makeHub(own: Accounts(own)).events(from: at(9), to: at(18)) }
        #expect(try await makeHub(mac: Accounts(Account("mac")), own: Accounts(own)).events(from: at(9), to: at(18)).isEmpty)
    }

    @Test func aSlowOneDoesNotHoldTheOthersAndTellsWhenItComes() async throws {
        let mac = Account("mac", [event("Lunch", at: 12, in: "home", of: "mac")])
        let own = Account("own", [event("Standup", at: 10, in: "work", of: "own")])
        own.hold()
        let hub = makeHub(mac: Accounts(mac), own: Accounts(own), patience: .milliseconds(30))
        let changes = hub.changes()
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.title) == ["Lunch"])
        own.release()
        for await _ in changes { break }
        // Whoever was told asks again, and it does not start over.
        own.hold()
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.title) == ["Standup", "Lunch"])
        #expect(own.asked == 1)
        own.release()
    }

    @Test func whoeverAsksOnceCanWaitLonger() async throws {
        let own = Account("own", [event("Standup", at: 10, in: "work", of: "own")])
        own.hold()
        let hub = makeHub(own: Accounts(own), patience: .zero)
        async let events = hub.events(from: at(9), to: at(18), patience: .seconds(60))
        try await until { own.asked > 0 }
        own.release()
        #expect(try await events.count == 1)
    }

    @Test func aFreshAnswerServesTheNextScreenUntilSomethingChanges() async throws {
        let own = Account("own", [event("Standup", at: 10, in: "work", of: "own")], freshness: .seconds(3600))
        let accounts = Accounts(own), hub = makeHub(own: accounts)
        _ = try await hub.events(from: at(9), to: at(18))
        #expect(try await hub.events(from: at(9.5), to: at(11)).count == 1)
        #expect(own.asked == 1)
        let changes = hub.changes()
        own.answer([])
        accounts.change()
        for await _ in changes { break }
        #expect(try await hub.events(from: at(9.5), to: at(11)).isEmpty)
        #expect(own.asked == 2)
    }

    /// What was being read when it changed is from before.
    @Test func aChangeDuringAReadingIsNotMissed() async throws {
        let own = Account("own", [event("Old", at: 10, in: "work", of: "own")], freshness: .seconds(3600))
        let accounts = Accounts(own), hub = makeHub(own: accounts)
        own.hold()
        async let before = hub.events(from: at(9), to: at(18))
        try await until { own.asked > 0 }
        let changes = hub.changes()
        accounts.change()
        for await _ in changes { break }
        async let after = hub.events(from: at(9), to: at(18))
        try await until { own.asked > 1 }
        own.answer([event("New", at: 10, in: "work", of: "own")])
        own.release()
        _ = try await (before, after)
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.title) == ["New"])
        #expect(own.asked == 2)
    }

    @Test func anAnswerGoesToItsAccountAndShowsAtOnce() async throws {
        let mac = Account("mac", [event("Planning", at: 10, uid: "a", in: "work", of: "mac")])
        let own = Account("own", [event("Planning", at: 10, uid: "a", in: "main", of: "own", reply: .pending)], freshness: .seconds(3600))
        let hub = makeHub(mac: Accounts(mac), own: Accounts(own))
        let planning = try #require(try await hub.events(from: at(9), to: at(18)).first)
        let changes = hub.changes()
        try await hub.reply(.accepted, to: planning)
        #expect(own.state.withLock { $0.replies.map(\.0) } == [.accepted])
        for await _ in changes { break }
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.reply) == [.accepted])
        #expect(own.asked == 1)
    }

    @Test func aRefusedAnswerChangesNothingAndSaysWhy() async throws {
        let own = Account("own", [event("Planning", at: 10, in: "main", of: "own", reply: .pending)], freshness: .seconds(3600))
        own.state.withLock { $0.replyFailure = Broken() }
        let accounts = Accounts(own), hub = makeHub(own: accounts)
        let planning = try #require(try await hub.events(from: at(9), to: at(18)).first)
        await #expect(throws: Broken.self) { try await hub.reply(.accepted, to: planning) }
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.reply) == [.pending])
        accounts.change()
        accounts.all.withLock { $0 = [] }
        await #expect(throws: CalendarFailure.accountGone) { try await hub.reply(.accepted, to: planning) }
    }

    @Test func whatWasDeclinedLeavesUnlessItWasJustNow() async throws {
        let own = Account("own", [
            event("No", at: 10, in: "main", of: "own", reply: .declined), event("Maybe", at: 11, in: "main", of: "own", reply: .pending),
        ], freshness: .seconds(3600))
        let now = MutexBox(at(9)), hub = makeHub(own: Accounts(own), now: now)
        let events = try await hub.events(from: at(9), to: at(18))
        #expect(events.map(\.title) == ["Maybe"])
        try await hub.reply(.declined, to: events[0])
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.reply) == [.declined])
        now.withLock { $0 = at(9).addingTimeInterval(CalendarHub.regret + 1) }
        #expect(try await hub.events(from: at(9), to: at(18)).isEmpty)
    }

    /// Google gives both copies of a meeting the same id.
    @Test func decliningWithOneAccountLeavesTheOtherAsItWas() async throws {
        let ana = Account("ana", [event("Planning", at: 10, uid: "a", in: "main", of: "ana", reply: .pending, id: "e")], freshness: .seconds(3600))
        let bia = Account("bia", [event("Planning", at: 10, uid: "a", in: "main", of: "bia", reply: .declined, id: "e")], freshness: .seconds(3600))
        let accounts = Accounts(ana, bia), hub = makeHub(own: accounts)
        let first = try #require(try await hub.events(from: at(9), to: at(18)).first)
        #expect(first.accountID == "ana")
        try await hub.reply(.declined, to: first)
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.accountID) == ["ana"])
        // Declined with the other one long ago: that one does not stay for the regret of this one.
        accounts.change(to: bia)
        #expect(try await hub.events(from: at(9), to: at(18)).isEmpty)
    }

    /// The other account said no long ago, and this one may still change its mind.
    @Test func decliningWithTheSecondAccountStaysForTheRegret() async throws {
        let ana = Account("ana", [event("Planning", at: 10, uid: "a", in: "main", of: "ana", reply: .declined, id: "e")], freshness: .seconds(3600))
        let bia = Account("bia", [event("Planning", at: 10, uid: "a", in: "main", of: "bia", reply: .pending, id: "e")], freshness: .seconds(3600))
        let hub = makeHub(own: Accounts(ana, bia))
        let first = try #require(try await hub.events(from: at(9), to: at(18)).first)
        try await hub.reply(.declined, to: first)
        #expect(try await hub.events(from: at(9), to: at(18)).map(\.accountID) == ["bia"])
    }

    @Test func whoeverSignsInAgainLeavesTheOldProblemBehind() async throws {
        let own = Account("own"), hub = makeHub(own: Accounts(own))
        own.fail(Broken())
        _ = try? await hub.events(from: at(9), to: at(18))
        #expect(await hub.accounts().map(\.problem) == ["broken"])
        await hub.forgetProblem(of: "own")
        #expect(await hub.accounts().map(\.problem) == [nil])
        // What it says of itself still counts.
        own.state.withLock { $0.problem = "It is off" }
        #expect(await hub.accounts().map(\.problem) == ["It is off"])
    }

    /// Declined in the account that can be answered: the copy of the Mac does not bring it back.
    @Test func aDeclinedMeetingDoesNotComeBackThroughTheMac() async throws {
        let mac = Account("mac", [event("Planning", at: 10, uid: "a", in: "work", of: "mac")])
        let own = Account("own", [event("Planning", at: 10, uid: "a", in: "main", of: "own", reply: .declined)])
        #expect(try await makeHub(mac: Accounts(mac), own: Accounts(own)).events(from: at(9), to: at(18)).isEmpty)
        // But whoever goes with another account goes.
        let other = Account("other", [event("Planning", at: 10, uid: "a", in: "main", of: "other", reply: .accepted)])
        let events = try await makeHub(own: Accounts(own, other)).events(from: at(9), to: at(18))
        #expect(events.map(\.accountID) == ["other"])
    }

    @Test func anInvitationOfTheMacKeepsItsWayOutUnlessItCanBeAnsweredHere() async throws {
        var waiting = event("Planning", at: 10, uid: "a", in: "work", of: "mac")
        waiting.awaitsReply = true
        waiting.url = URL(filePath: "/System/Applications/Calendar.app")
        let mac = Account("mac", [waiting])
        #expect(try await makeHub(mac: Accounts(mac)).events(from: at(9), to: at(18)).first?.awaitsReply == true)
        let own = Account("own", [event("Planning", at: 10, uid: "a", in: "main", of: "own", reply: .pending)])
        let event = try #require(try await makeHub(mac: Accounts(mac), own: Accounts(own)).events(from: at(9), to: at(18)).first)
        #expect(event.awaitsReply == nil && event.reply == .pending)
    }

    @Test func anAccountThatIsRemovedTakesItsEventsAlong() async throws {
        let own = Account("own", [event("Standup", at: 10, in: "work", of: "own")], freshness: .seconds(3600))
        let accounts = Accounts(own), hub = makeHub(own: accounts)
        #expect(try await hub.events(from: at(9), to: at(18)).count == 1)
        #expect(await hub.hasOwnAccounts())
        accounts.change(to: Account("mac"))
        #expect(try await hub.events(from: at(9), to: at(18)).isEmpty)
        accounts.all.withLock { $0 = [] }
        #expect(await !hub.hasOwnAccounts())
        #expect(await !makeHub(mac: Accounts(Account("mac"))).hasOwnAccounts())
    }

    @Test func theLimitsOfAPeriodCount() async throws {
        let own = Account("own", [
            event("Ended", at: 8, in: "a", of: "own"), event("Running", at: 8.5, in: "a", of: "own"), event("Reminder", at: 9, for: 0, in: "a", of: "own"),
            event("Next", at: 11, in: "a", of: "own"),
        ])
        #expect(try await makeHub(own: Accounts(own)).events(from: at(9), to: at(11)).map(\.title) == ["Running", "Reminder"])
    }
}

@Suite struct MacCalendarsTests {
    private func item(_ name: String) -> CalendarAccount.Item { .init(id: name, name: name, colorHex: "#FFFFFF") }

    @Test func eachAccountHasTheNameAndTheMarkOfItsService() {
        let accounts = AppLanguage.speaking(.english) {
            MacCalendars.accounts([
                .init(id: "1", title: "Other", kind: .subscribed, calendars: [item("Holidays")]),
                .init(id: "2", title: "Google", kind: .calDAV, calendars: [item("Team"), item("luiza@example.com")]),
                .init(id: "3", title: "iCloud", kind: .calDAV, calendars: [item("Home")]),
                .init(id: "4", title: "Exchange", kind: .exchange, calendars: [item("Calendar")]),
                .init(id: "5", title: "Fastmail", kind: .calDAV, calendars: [item("Personal")]),
                .init(id: "6", title: "On My Mac", kind: .local, calendars: []),
                .init(id: "7", title: "Birthdays", kind: .birthdays, calendars: [item("Birthdays")]),
            ])
        }
        #expect(accounts.map(\.name) == ["luiza@example.com", "iCloud", "Exchange", "Fastmail", "On this Mac"])
        #expect(accounts.map(\.serviceID) == ["google-calendar", "icloud", "outlook", nil, nil])
        #expect(accounts.last?.calendars.map(\.name) == ["Holidays", "Birthdays"])
        #expect(Set(accounts.map(\.id)).count == 5)
    }

    @Test func occurrencesOfASeriesShareTheirIdentifier() {
        let exchange = "040000008200E00074C5B7101A82E008"
        #expect(EventJoin.normalized(exchange + "07EB0105" + "ab") == exchange + "00000000" + "AB")
        #expect(EventJoin.normalized("abc@google.com/RID=700000000") == "abc@google.com")
        #expect(EventJoin.normalized("CamelCase@Host") == "CamelCase@Host")
    }
}

/// Waits for something that stays once it happened.
func until(isolation: isolated (any Actor)? = #isolation, _ condition: () -> Bool) async throws {
    for _ in 0..<5_000 {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("it never happened")
}
