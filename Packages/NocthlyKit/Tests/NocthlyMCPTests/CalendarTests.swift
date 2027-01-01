import Foundation
import MCP
import NocthlyCore
import Testing
@testable import NocthlyMCP

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private let saoPaulo = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt

private func date(_ text: String) -> Date { (try? Date(text, strategy: .iso8601)) ?? .distantPast }

private func period(_ start: String, _ end: String) -> DateInterval { DateInterval(start: date(start), end: date(end)) }

// MARK: Google

@Suite struct GoogleEventsTests {
    private let item = CalendarAccount.Item(id: "a/main", name: "Main", colorHex: "#039BE5")
    private let day = period("2026-01-22T03:00:00Z", "2026-01-23T03:00:00Z")

    private func events(_ name: String, canReply: Bool = true) throws -> [CalendarEvent] {
        GoogleEvents.events(try JSONValue(parsing: fixture(name)), in: item, of: "a", canReply: canReply, period: day, timeZone: saoPaulo)
    }

    @Test func anInvitationKnowsWhoWhereAndWhatWasAnswered() throws {
        let event = try #require(try events("google-events-1.json").first)
        #expect(event.title == "Planejamento do trimestre")
        #expect(event.start == date("2026-01-22T18:00:00Z") && event.end == date("2026-01-22T19:00:00Z"))
        #expect(event.attendees == ["Theo Brandt"])
        #expect(event.joinURL?.absoluteString == "https://meet.google.com/abc-defg-hij")
        #expect(event.location == "Sala Azul" && event.colorHex == "#039BE5")
        #expect(event.reply == .pending)
        #expect(event.uid == "plan1@google.com" && event.id == "plan1@plan1")
        #expect(event.calendarID == "a/main" && event.accountID == "a")
        #expect(try events("google-events-1.json", canReply: false).first?.reply == nil)
    }

    @Test func anOccurrenceKeepsItsSeriesAndItsOwnTime() throws {
        let events = try events("google-events-1.json")
        #expect(events.count == 2, "a cancelled one is not in the agenda")
        #expect(events[1].id == "weekly@weekly_20260122T130000Z" && events[1].uid == "weekly@google.com")
        #expect(events[1].start == date("2026-01-22T13:30:00Z"))
        #expect(events[1].reply == nil, "nobody invites themselves")
        #expect(events[1].colorHex == "#D50000")
    }

    @Test func aDayIsADayAndAnInvitationFromOutsideHasNoGuessedIdentifier() throws {
        let events = try events("google-events-2.json")
        #expect(events[0].uid == nil && events[0].reply == .tentative)
        #expect(events[0].joinURL?.host() == "acme.zoom.us")
        #expect(events[1].isAllDay && events[1].reply == nil && events[1].colorHex == "#33B679")
        #expect(events[1].start == date("2026-01-22T03:00:00Z") && events[1].end == date("2026-01-24T03:00:00Z"))
    }

    /// The answer may bring the series with the times of its first day, as the reference says.
    @Test func aSeriesIsWrittenOutDayByDay() throws {
        let json = try JSONValue(parsing: """
            {"events":[
             {"id":"daily","summary":"Standup","recurrence":["RRULE:FREQ=WEEKLY;BYDAY=TU,TH","EXDATE;TZID=America/Sao_Paulo:20260127T093000"],
              "start":{"dateTime":"2025-11-04T09:30:00-03:00","timeZone":"America/Sao_Paulo"},"end":{"dateTime":"2025-11-04T09:45:00-03:00","timeZone":"America/Sao_Paulo"},
              "attendees":[{"self":true,"responseStatus":"needsAction"}]},
             {"id":"daily_20260129T123000Z","recurringEventId":"daily","summary":"Standup later","originalStartTime":{"dateTime":"2026-01-29T09:30:00-03:00"},
              "start":{"dateTime":"2026-01-29T15:00:00-03:00"},"end":{"dateTime":"2026-01-29T15:15:00-03:00"}}
            ]}
            """)
        let events = GoogleEvents.events(
            json, in: item, of: "a", canReply: true, period: period("2026-01-20T03:00:00Z", "2026-01-31T03:00:00Z"), timeZone: saoPaulo
        )
        #expect(events.map(\.start) == ["2026-01-20T12:30:00Z", "2026-01-22T12:30:00Z", "2026-01-29T18:00:00Z"].map(date))
        #expect(Set(events.map(\.id)).count == 3)
        #expect(events.allSatisfy { $0.reply == nil && $0.uid == "daily@google.com" })
    }

    @Test func onlyOneAddressTellsWhoseTheAccountIs() {
        typealias Item = GoogleEvents.Calendar
        let shared = Item(id: "x@group.calendar.google.com", name: "x")
        #expect(GoogleEvents.address(in: [shared, Item(id: "luiza@example.com", name: "Luiza")]) == "luiza@example.com")
        #expect(GoogleEvents.address(in: [Item(id: "theo@example.com", name: "Theo"), Item(id: "luiza@example.com", name: "Luiza")]) == nil)
    }
}

@Suite struct RecurrenceTextTests {
    private func starts(_ rules: String..., from first: String, in range: DateInterval, lasting length: TimeInterval = 3600) -> [Date] {
        RecurrenceText(rules, timeZone: saoPaulo).starts(from: date(first), touching: range, lasting: length)
    }

    @Test func theUsualRules() {
        let january = period("2026-01-01T03:00:00Z", "2026-02-01T03:00:00Z")
        #expect(starts("RRULE:FREQ=MONTHLY;BYDAY=2WE", from: "2025-10-08T13:00:00Z", in: january) == [date("2026-01-14T13:00:00Z")])
        #expect(starts("RRULE:FREQ=MONTHLY;BYDAY=-1FR", from: "2025-10-31T13:00:00Z", in: january) == [date("2026-01-30T13:00:00Z")])
        #expect(starts("RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO", from: "2026-01-05T13:00:00Z", in: january).count == 2)
        #expect(starts("RRULE:FREQ=DAILY;COUNT=3", from: "2026-01-05T13:00:00Z", in: january).count == 3)
        #expect(starts("RRULE:FREQ=DAILY;UNTIL=20260107T130000Z", from: "2026-01-05T13:00:00Z", in: january).count == 3)
        #expect(starts("RRULE:FREQ=DAILY;UNTIL=20260107", from: "2026-01-05T13:00:00Z", in: january).count == 3)
        #expect(starts("RRULE:FREQ=YEARLY", from: "2020-01-05T13:00:00Z", in: january) == [date("2026-01-05T13:00:00Z")])
        #expect(starts("RDATE;TZID=America/Sao_Paulo:20260109T100000,20260110T100000", from: "2025-01-05T13:00:00Z", in: january).count == 2)
        #expect(starts("nonsense", "RRULE:FREQ=SOMETIMES", from: "2025-01-05T13:00:00Z", in: january).isEmpty)
    }

    /// Ten in the morning stays ten in the morning.
    @Test func theHourSurvivesDaylightSavingTime() {
        let newYork = TimeZone(identifier: "America/New_York") ?? .gmt
        let march = period("2026-03-01T05:00:00Z", "2026-03-16T04:00:00Z")
        let starts = RecurrenceText(["RRULE:FREQ=WEEKLY"], timeZone: newYork).starts(from: date("2026-03-02T15:00:00Z"), touching: march, lasting: 60)
        #expect(starts == [date("2026-03-02T15:00:00Z"), date("2026-03-09T14:00:00Z")])
    }

    @Test func oneThatStartedBeforeThePeriodAndGoesOnIsInIt() {
        let night = period("2026-01-06T03:00:00Z", "2026-01-06T04:00:00Z")
        #expect(starts("RRULE:FREQ=DAILY;COUNT=5", from: "2026-01-05T02:30:00Z", in: night, lasting: 3600).count == 1)
    }
}

@Suite struct GoogleCalendarsTests {


    /// The server of Google as its reference describes it.
    private func service(_ asked: MutexBox<[(String, [String: Value])]>, tools: [Tool]? = nil, failing: Set<String> = []) -> FakeService {
        let tools = tools ?? [.fake("list_calendars", readOnly: true), .fake("list_events", readOnly: true), .fake("respond_to_event")]
        return FakeService(tools) { params in
            asked.withLock { $0.append((params.name, params.arguments ?? [:])) }
            let page = params.arguments?["pageToken"]?.stringValue
            if let calendar = params.arguments?["calendarId"]?.stringValue, failing.contains(calendar) {
                return .init(content: [.text("Not found: \(calendar)")], isError: true)
            }
            let text = switch params.name {
            case "list_calendars": try fixture(page == nil ? "google-calendars-1.json" : "google-calendars-2.json")
            case "list_events" where params.arguments?["calendarId"]?.stringValue == "luiza@example.com":
                try fixture(page == nil ? "google-events-1.json" : "google-events-2.json")
            case "list_events": #"{"summary":"x","accessRole":"reader"}"#
            default: #"{"id":"plan1"}"#
            }
            return .init(content: [.text(text)])
        }
    }

    private func source(_ harness: Harness) async throws -> any CalendarSource {
        try await harness.manager.start()
        await harness.wait { $0.status.isConnected }
        return try #require(await GoogleCalendars(connections: harness.manager).sources().first)
    }

    @Test func readsEveryPageOfEveryCalendarThatIsShown() async throws {
        let asked = MutexBox<[(String, [String: Value])]>([])
        let harness = Harness([.service("google-calendar")], opener: .fake(service(asked)))
        let source = try await source(harness)
        let account = try #require(await source.accounts().first)
        #expect(account.name == "luiza@example.com" && account.route == .google && account.serviceID == "google-calendar")
        #expect(account.calendars.map(\.name) == ["luiza@example.com", "Time de produto", "Feriados no Brasil"])
        #expect(Set(account.calendars.map(\.colorHex)).count == 3)

        let events = try await source.events(
            from: date("2026-01-22T03:00:00Z"), to: date("2026-01-23T03:00:00Z"), hidden: ["\(source.id)/c_1a2b@group.calendar.google.com"]
        )
        #expect(events.count == 4)
        #expect(events.filter { $0.reply != nil }.count == 2)
        #expect(harness.approvals.asked.withLock { $0.isEmpty }, "reading the agenda asks nobody")
        let lists = asked.withLock { $0.filter { $0.0 == "list_events" } }
        #expect(Set(lists.compactMap { $0.1["calendarId"]?.stringValue }) == ["luiza@example.com", "pt-br.brazilian#holiday@group.v.calendar.google.com"])
        #expect(lists.compactMap { $0.1["pageToken"]?.stringValue } == ["e2"])
        // The time of the person, and the zone apart.
        let zone = TimeZone.current.identifier
        #expect(lists.allSatisfy { $0.1["timeZone"]?.stringValue == zone })
        #expect(lists.allSatisfy { $0.1["startTime"]?.stringValue?.wholeMatch(of: /2026-01-2\dT\d\d:\d\d:\d\d/) != nil })
        // The list of calendars is read once.
        #expect(asked.withLock { $0.filter { $0.0 == "list_calendars" }.count } == 2)
    }

    @Test func theTimeOfThePersonHasNoZone() {
        #expect(GoogleCalendar.local(date("2026-01-22T03:00:00Z"), in: saoPaulo) == "2026-01-22T00:00:00")
    }

    @Test func anAnswerGoesToTheEventInItsCalendar() async throws {
        let asked = MutexBox<[(String, [String: Value])]>([])
        let source = try await source(Harness([.service("google-calendar")], opener: .fake(service(asked))))
        let events = try await source.events(from: date("2026-01-22T03:00:00Z"), to: date("2026-01-23T03:00:00Z"), hidden: [])
        let plan = try #require(events.first { $0.title == "Planejamento do trimestre" })
        try await source.reply(.tentative, to: plan)
        let last = try #require(asked.withLock { $0.last })
        #expect(last.0 == "respond_to_event")
        #expect(last.1 == ["eventId": "plan1", "calendarId": "luiza@example.com", "responseStatus": "tentative"])
    }

    @Test func anEventIsWrittenAsTheToolWantsIt() async throws {
        let asked = MutexBox<[(String, [String: Value])]>([])
        let create = Tool(name: "create_event", inputSchema: try JSONDecoder().decode(Value.self, from: Data(fixture("google-create-event.json").utf8)))
        let tools: [Tool] = [.fake("list_calendars", readOnly: true), .fake("list_events", readOnly: true), create]
        let harness = Harness([.service("google-calendar")], opener: .fake(service(asked, tools: tools)))
        let source = try await source(harness)
        let start = date("2026-01-22T18:00:00Z")
        let event = try await source.create(
            CalendarDraft(title: "Review", start: start, end: start.addingTimeInterval(1800), guests: ["ana@acme.test"], notes: "Agenda", wantsCall: true), in: nil
        )
        let last = try #require(asked.withLock { $0.last })
        #expect(last.0 == "create_event" && last.1 == [
            "summary": "Review", "startTime": .string(GoogleCalendar.local(start, in: .current)), "endTime": .string(GoogleCalendar.local(start.addingTimeInterval(1800), in: .current)),
            "timeZone": .string(TimeZone.current.identifier), "calendarId": "luiza@example.com", "attendees": [["email": "ana@acme.test"]], "description": "Agenda", "addGoogleMeetUrl": true,
        ])
        // What came back says nothing about the event, and it was made all the same.
        #expect(event.title == "Review" && event.start == start && event.accountID == source.id)
        let shared = "\(source.id)/c_1a2b@group.calendar.google.com"
        _ = try await source.create(CalendarDraft(title: "Trip", start: start, end: start.addingTimeInterval(86_400), isAllDay: true), in: shared)
        let trip = try #require(asked.withLock { $0.last?.1 })
        #expect(trip["calendarId"] == "c_1a2b@group.calendar.google.com" && trip["allDay"] == true && trip["attendees"] == nil)
    }

    @Test func whatGoogleSaysAboutAnEventIsWhatIsShown() async throws {
        let refusing = FakeService([.fake("create_event")]) { _ in .init(content: [.text("Invalid start time.")], isError: true) }
        let source = try await source(Harness([.service("google-calendar")], opener: .fake(refusing)))
        await #expect {
            try await source.create(CalendarDraft(title: "x", start: .now, end: .now.addingTimeInterval(60)), in: nil)
        } throws: { $0.localizedDescription == "Invalid start time." }
    }

    @Test func aCalendarThatIsNoLongerSharedDoesNotTakeTheOthersAlong() async throws {
        let shared = service(MutexBox([]), failing: ["c_1a2b@group.calendar.google.com"])
        let source = try await source(Harness([.service("google-calendar")], opener: .fake(shared)))
        #expect(try await source.events(from: date("2026-01-22T03:00:00Z"), to: date("2026-01-23T03:00:00Z"), hidden: []).count == 4)
        // And its name says so, instead of nobody knowing why it is empty.
        let problems = try #require(await source.accounts().first).calendars.map(\.problem)
        #expect(problems == [nil, "Not found: c_1a2b@group.calendar.google.com", nil])

        let own = service(MutexBox([]), failing: ["luiza@example.com"])
        let broken = try await self.source(Harness([.service("google-calendar")], opener: .fake(own)))
        await #expect(throws: (any Error).self) {
            try await broken.events(from: date("2026-01-22T03:00:00Z"), to: date("2026-01-23T03:00:00Z"), hidden: [])
        }
    }

    /// Google's list leaves out what is shared and was not subscribed to.
    @Test func aCalendarIsReadByItsAddress() async throws {
        let shared = #"{"summary":"Theo","accessRole":"freeBusyReader","events":[{"id":"b","start":{"dateTime":"2026-01-22T13:00:00Z"},"end":{"dateTime":"2026-01-22T14:00:00Z"}},{"start":{"dateTime":"2026-01-22T15:00:00Z"},"end":{"dateTime":"2026-01-22T16:00:00Z"}}]}"#
        let service = FakeService([.fake("list_calendars", readOnly: true), .fake("list_events", readOnly: true)]) { params in
            switch params.arguments?["calendarId"]?.stringValue {
            case nil: .init(content: [.text(#"{"calendars":[{"id":"luiza@example.com","summary":"Luiza"}]}"#)])
            case "theo@example.com": .init(content: [.text(shared)])
            case "luiza@example.com": .init(content: [.text(#"{"accessRole":"owner"}"#)])
            default: .init(content: [.text("Not found")], isError: true)
            }
        }
        let harness = Harness([.service("google-calendar")], opener: .fake(service))
        try await harness.manager.start()
        await harness.wait { $0.status.isConnected }
        let google = GoogleCalendars(connections: harness.manager) { _ in ["theo@example.com"] }
        let source = try #require(await google.sources().first as? GoogleCalendar)
        let events = try await source.events(from: date("2026-01-22T03:00:00Z"), to: date("2026-01-23T03:00:00Z"), hidden: [])
        #expect(events.count == 2 && Set(events.map(\.id)).count == 2)
        #expect(events.allSatisfy { $0.title == L("Ocupado", "Busy") && $0.isShared == true && $0.reply == nil })
        let theo = try #require(await source.accounts().first?.calendars.last)
        #expect(theo.name == "Theo" && theo.isAdded == true && theo.showsOnlyBusy == true && theo.problem == nil)
        try await source.check("theo@example.com")
        await #expect(throws: (any Error).self) { try await source.check("nobody@example.com") }
    }

    /// Read without asking, so it has to be Google's own server, and tools that say they only read.
    @Test func onlyTheOfficialServerAndItsReadingToolsCount() async throws {
        var impostor = ConnectionConfig.custom("Google Calendar")
        impostor.catalogID = "google-calendar"
        var off = ConnectionConfig.service("google-calendar")
        off.isEnabled = false
        let harness = Harness([impostor, off, .service("gmail")], opener: .fake(service(MutexBox([]))))
        #expect(await GoogleCalendars(connections: harness.manager).sources().isEmpty)

        let writing = service(MutexBox([]), tools: [.fake("list_calendars", readOnly: true), .fake("list_events")])
        let source = try await source(Harness([.service("google-calendar")], opener: .fake(writing)))
        await #expect(throws: ConnectionError.toolUnavailable("list_events")) {
            try await source.events(from: date("2026-01-22T03:00:00Z"), to: date("2026-01-23T03:00:00Z"), hidden: [])
        }
    }

    @Test func aBlockedAnswerIsNotOffered() async throws {
        var config = ConnectionConfig.service("google-calendar")
        config.policies = ["respond_to_event": .block]
        let source = try await source(Harness([config], opener: .fake(service(MutexBox([])))))
        let events = try await source.events(from: date("2026-01-22T03:00:00Z"), to: date("2026-01-23T03:00:00Z"), hidden: [])
        #expect(events.count == 4 && events.allSatisfy { $0.reply == nil })
    }

    @Test func aConnectionThatFailedSaysWhy() async throws {
        let service = service(MutexBox([]))
        await service.failNext([ConnectionError.signInRequired])
        let harness = Harness([.service("google-calendar")], opener: .fake(service), attempts: 1)
        try await harness.manager.start()
        await harness.wait { $0.status.failure != nil }
        let google = GoogleCalendars(connections: harness.manager), source = try #require(await google.sources().first)
        #expect(await source.accounts().first?.problem == ConnectionError.signInRequired.errorDescription)
        await #expect(throws: (any Error).self) { try await source.events(from: .distantPast, to: .distantFuture, hidden: []) }

        // And once it is back, the agenda is told.
        let changes = google.changes()
        let id = try #require(UUID(uuidString: source.id))
        await harness.manager.connect(id: id)
        for await _ in changes { break }
        #expect(await google.sources().first?.accounts().first?.problem == nil)
    }
}
