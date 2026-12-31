import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMCP

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private let start = (try? Date("2026-01-22T03:00:00Z", strategy: .iso8601)) ?? .distantPast
private let end = start.addingTimeInterval(86_400)
private let saoPaulo = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt

/// Microsoft in this process: a script of answers, and what was asked.
private final class Microsoft: Sendable {
    typealias Answer = @Sendable (URLRequest) throws -> (Int, [String: String], String)?

    let asked = MutexBox<[URLRequest]>([])
    /// Tried in order, before the usual ones.
    let answers = MutexBox<[Answer]>([])
    let clock = MutexBox(start)
    let waits = MutexBox<[TimeInterval]>([])
    let opened = MutexBox<[URL]>([])
    /// What the browser does with the page.
    let browser: @Sendable (URL) async -> Void

    init(browser: @escaping @Sendable (URL) async -> Void = { _ in }) { self.browser = browser }

    func on(_ part: String, _ status: Int, _ body: String = "{}", headers: [String: String] = [:], times: Int = .max) {
        let left = MutexBox(times)
        answers.withLock {
            $0.append { request in
                guard request.url?.absoluteString.contains(part) == true, left.withLock({ left in
                    defer { left -= 1 }
                    return left > 0
                }) else { return nil }
                return (status, headers, body)
            }
        }
    }

    var send: WebSend {
        { [self] request in
            asked.withLock { $0.append(request) }
            let answer = try answers.withLock { $0 }.lazy.compactMap { try $0(request) }.first ?? usual(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: answer.0, httpVersion: nil, headerFields: answer.1)!
            return (Data(answer.2.utf8), response)
        }
    }

    private func usual(_ request: URLRequest) throws -> (Int, [String: String], String) {
        let address = request.url?.absoluteString ?? ""
        return switch true {
        case address.contains("/oauth2/v2.0/token"):
            (200, [:], #"{"token_type":"Bearer","expires_in":3599,"access_token":"new","refresh_token":"next"}"#)
        case address.contains("/me?"): (200, [:], #"{"mail":"Luiza@example.com","userPrincipalName":"luiza_x#EXT#@example.com"}"#)
        case address.contains("AAMkMain%3D/calendarView?$skip"): (200, [:], try fixture("graph-events-2.json"))
        case address.contains("AAMkMain%3D/calendarView"): (200, [:], try fixture("graph-events-1.json"))
        case address.contains("/calendarView"): (200, [:], #"{"value":[]}"#)
        case address.contains("/me/calendars"): (200, [:], try fixture("graph-calendars.json"))
        case request.httpMethod == "POST": (202, [:], "")
        default: (404, [:], "{}")
        }
    }

    func signIn() -> MicrosoftSignIn {
        MicrosoftSignIn(clientID: "client-1", send: send, openURL: { [self] url in
            opened.withLock { $0.append(url) }
            Task { await browser(url) }
        }, now: { [clock] in clock.withLock { $0 } })
    }

    func calendar(
        _ secrets: InMemorySecretStore = InMemorySecretStore(), tokens: MicrosoftSignIn.Tokens? = nil, zone: TimeZone = saoPaulo
    ) async throws -> MicrosoftCalendar {
        let account = SavedCalendarAccount(route: .outlook, name: "luiza@example.com")
        let calendar = MicrosoftCalendar(account, signIn: signIn(), secrets: secrets, timeZone: { zone }) { [waits, clock] seconds in
            waits.withLock { $0.append(seconds) }
            clock.withLock { $0 += seconds }
        }
        try await calendar.use(tokens ?? .init(access: "good", refresh: "first", expires: start.addingTimeInterval(3600)))
        return calendar
    }

    func tokenRequests() -> [[String: String]] {
        asked.withLock { $0 }.filter { $0.url?.path().hasSuffix("/token") == true }.map { request in
            StubRequest(method: "POST", url: request.url!, headers: [:], body: request.httpBody ?? Data()).form
        }
    }
}

@Suite struct MicrosoftSignInTests {
    /// Goes back with what the page would send, as the browser of the person does.
    private static func answering(_ query: @escaping @Sendable ([String: String]) -> String) -> @Sendable (URL) async -> Void {
        { page in
            let items = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let values = items.reduce(into: [String: String]()) { $0[$1.name] = $1.value }
            guard let redirect = values["redirect_uri"]?.replacingOccurrences(of: "localhost", with: "127.0.0.1"),
                  let url = URL(string: "\(redirect)/?\(query(values))&state=\(values["state"] ?? "")")
            else { return }
            let session = URLSession(configuration: .ephemeral)
            _ = try? await session.data(from: url)
            session.finishTasksAndInvalidate()
        }
    }

    @Test func thePageAsksForLittleAndProvesWhoAsks() async throws {
        let microsoft = Microsoft(browser: Self.answering { _ in "code=the-code" })
        let tokens = try await microsoft.signIn().signIn(hint: "luiza@example.com")
        #expect(tokens == .init(access: "new", refresh: "next", expires: start.addingTimeInterval(3599)))

        let page = try #require(microsoft.opened.withLock { $0.first })
        let items = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let values = items.reduce(into: [String: String]()) { $0[$1.name] = $1.value }
        #expect(page.absoluteString.hasPrefix("https://login.microsoftonline.com/common/oauth2/v2.0/authorize?"))
        #expect(values["scope"] == "offline_access https://graph.microsoft.com/User.Read https://graph.microsoft.com/Calendars.ReadWrite")
        #expect(values["client_id"] == "client-1" && values["response_type"] == "code" && values["code_challenge_method"] == "S256")
        #expect(values["prompt"] == "select_account" && values["login_hint"] == "luiza@example.com")
        // Any port, and nothing after it.
        #expect(values["redirect_uri"]?.wholeMatch(of: /http:\/\/localhost:\d+/) != nil)

        let form = try #require(microsoft.tokenRequests().first)
        #expect(form["code"] == "the-code" && form["grant_type"] == "authorization_code" && form["redirect_uri"] == values["redirect_uri"])
        #expect(form["code_verifier"].map(MicrosoftSignIn.challenge) == values["code_challenge"])
        #expect(form["client_secret"] == nil)
    }

    /// The example of RFC 7636, appendix B.
    @Test func theChallengeIsTheOneOfTheStandard() {
        #expect(MicrosoftSignIn.challenge(of: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(MicrosoftSignIn.random() != MicrosoftSignIn.random())
        #expect(MicrosoftSignIn.random().count == 43)
    }

    @Test(arguments: [
        ("error=access_denied&error_description=AADSTS65004%3A+User+declined+to+consent", CalendarSignInFailure.refused),
        ("error=access_denied", .refused),
        ("error=access_denied&error_description=AADSTS90094%3A+Admin+consent+is+required.", .needsAdministrator),
        ("error=consent_required&error_description=AADSTS65001%3A+No", .needsAdministrator),
    ])
    func aRefusalSaysWhatHappened(answer: String, failure: CalendarSignInFailure) async {
        let microsoft = Microsoft(browser: Self.answering { _ in answer })
        await #expect(throws: failure) { try await microsoft.signIn().signIn(hint: nil) }
        #expect(microsoft.asked.withLock { $0.isEmpty })
    }

    @Test func numbersBecomeWords() {
        func words(_ code: Int) -> String? { MicrosoftSignIn.failure("invalid_request", "AADSTS\(code): Trace ID: 1").errorDescription }
        AppLanguage.speaking(.english) {
            #expect(words(53003)?.contains("rules of your company") == true)
            #expect(words(700016)?.contains("not registered") == true)
            #expect(words(12345)?.contains("12345") == true)
            #expect(words(12345)?.contains("Trace") == false)
            #expect(MicrosoftSignIn.failure(nil, nil).errorDescription == "Microsoft refused the sign-in.")
        }
    }

    @Test func givingUpClosesTheDoor() async throws {
        let microsoft = Microsoft(), signIn = microsoft.signIn()
        let task = Task { try await signIn.signIn(hint: nil) }
        while microsoft.opened.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(5)) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func theAdministratorGetsAPageOfTheirOwn() throws {
        let page = try #require(Microsoft().signIn().approvalPage).absoluteString
        #expect(page.hasPrefix("https://login.microsoftonline.com/organizations/v2.0/adminconsent?client_id=client-1&scope="))
        #expect(page.contains("Calendars.ReadWrite") && page.hasSuffix("&redirect_uri=http%3A%2F%2Flocalhost&state=nocthly"))
        #expect(MicrosoftSignIn(clientID: "", send: { _ in throw URLError(.badURL) }, openURL: { _ in }).approvalPage == nil)
    }
}

@Suite struct MicrosoftCalendarTests {
    @Test func theCalendarsOfTheAccountStartWithItsOwn() async throws {
        let account = try #require(await Microsoft().calendar().accounts().first)
        #expect(account.calendars.map(\.name) == ["Calendário", "Equipe", "Antiga"])
        #expect(account.calendars.map(\.colorHex) == ["#28A8EA", "#33B679", "#0078D4"])
        #expect(account.serviceID == "outlook" && account.route == .outlook && account.problem == nil)
    }

    @Test func readsEveryPageInTheTimeOfThePerson() async throws {
        let microsoft = Microsoft(), calendar = try await microsoft.calendar()
        let events = try await calendar.events(from: start, to: end, hidden: ["\(calendar.id)/AAMkGone="]).sorted { $0.start < $1.start }
        #expect(events.map(\.title) == ["Feriado", "Foco", "Alinhamento", "Demonstração"])
        let (day, own, call, demo) = (events[0], events[1], events[2], events[3])
        #expect(day.isAllDay && day.start == start && day.end == end && day.reply == nil)
        #expect(own.reply == nil && own.joinURL == nil && own.location == nil)
        #expect(call.start == start.addingTimeInterval(15 * 3600) && call.reply == .pending)
        #expect(call.id == "AAMkSeries=@AAMkOcc1=" && call.attendees == ["Theo Brandt"] && call.joinURL?.host() == "teams.microsoft.com")
        #expect(call.uid == "040000008200E00074C5B7101A82E00807EA0116AABB")
        // Written in UTC, and right all the same.
        #expect(demo.start == start.addingTimeInterval(17 * 3600) && demo.reply == .tentative && demo.joinURL?.host() == "acme.zoom.us")

        let asked = microsoft.asked.withLock { $0 }
        #expect(asked.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer good" })
        #expect(asked.allSatisfy { $0.url?.host() == "graph.microsoft.com" }, "the token goes nowhere else")
        #expect(!asked.contains { $0.url?.absoluteString.contains("AAMkGone") == true })
        // A name with a slash is still one part of the address.
        #expect(asked.contains { $0.url?.absoluteString.contains("/AAMk%2Fshared%2B%3D/calendarView") == true })
        let views = asked.filter { $0.url?.absoluteString.contains("calendarView") == true }
        #expect(views.allSatisfy { $0.value(forHTTPHeaderField: "Prefer") == "outlook.timezone=\"America/Sao_Paulo\"" })
        #expect(views.first?.url?.absoluteString.contains("startDateTime=2026-01-22T03%3A00%3A00Z&startDateTime") == false)
        #expect(views.contains { $0.url?.absoluteString.contains("startDateTime=2026-01-22T03%3A00%3A00Z") == true })
    }

    /// Midnight of who made it is another hour here.
    @Test(arguments: [("2026-01-21T15:00:00.0000000", "Asia/Tokyo"), ("2026-01-22T03:00:00.0000000", "America/Sao_Paulo"), ("2026-01-22T00:00:00.0000000", "Asia/Tokyo")])
    func aWholeDayStaysOnItsDay(written: String, zone: String) throws {
        let zone = try #require(TimeZone(identifier: zone))
        let page = try JSONValue(parsing: """
            {"value":[{"id":"d","subject":"Holiday","isAllDay":true,"start":{"dateTime":"\(written)","timeZone":"UTC"},"end":{"dateTime":"\(written)","timeZone":"UTC"}}]}
            """)
        let event = try #require(MicrosoftEvents.events(page, in: .init(id: "a/c", name: "", colorHex: ""), of: "a", canReply: true, timeZone: zone, me: "").first)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        #expect(calendar.dateComponents([.year, .month, .day, .hour], from: event.start) == DateComponents(year: 2026, month: 1, day: 22, hour: 0))
    }

    @Test func aZoneMicrosoftDoesNotKnowIsReadInUTC() async throws {
        let microsoft = Microsoft()
        microsoft.answers.withLock {
            $0.append { request in
                request.value(forHTTPHeaderField: "Prefer") != nil && request.url?.absoluteString.contains("calendarView") == true
                    ? (400, [:], #"{"error":{"code":"ErrorInvalidParameter"}}"#) : nil
            }
        }
        #expect(try await microsoft.calendar().events(from: start, to: end, hidden: []).count == 4)
    }

    @Test func somebodyElsesCalendarCannotBeAnsweredAndMayDisappear() async throws {
        let microsoft = Microsoft()
        microsoft.on("AAMk%2Fshared", 200, #"{"value":[{"id":"x","subject":"Theirs","isOrganizer":false,"responseStatus":{"response":"notResponded"},"start":{"dateTime":"2026-01-22T15:00:00","timeZone":"UTC"},"end":{"dateTime":"2026-01-22T16:00:00","timeZone":"UTC"}}]}"#)
        microsoft.on("AAMkGone", 404, #"{"error":{"code":"ErrorItemNotFound"}}"#)
        let events = try await microsoft.calendar().events(from: start, to: end, hidden: [])
        #expect(events.count == 5)
        #expect(events.first { $0.title == "Theirs" }?.reply == nil)

        microsoft.on("AAMkMain", 403)
        await #expect(throws: (any Error).self) { try await microsoft.calendar().events(from: start, to: end, hidden: []) }
    }

    @Test func createsAnEventOnce() async throws {
        let microsoft = Microsoft()
        let made = #"{"id":"n1","subject":"Review","isOrganizer":true,"start":{"dateTime":"2026-01-22T15:00:00","timeZone":"America/Sao_Paulo"},"end":{"dateTime":"2026-01-22T15:30:00","timeZone":"America/Sao_Paulo"},"onlineMeeting":{"joinUrl":"https://teams.live.com/meet/1"}}"#
        microsoft.on("/events", 503, headers: ["Retry-After": "1"], times: 1)
        microsoft.on("/events", 201, made)
        let calendar = try await microsoft.calendar(), begin = start
        let event = try await calendar.create(
            CalendarDraft(title: "Review", start: begin, end: begin.addingTimeInterval(1800), guests: ["ana@acme.test"], location: "Room", wantsCall: true), in: nil
        )
        #expect(event.title == "Review" && event.joinURL?.host() == "teams.live.com" && event.id == "n1@n1")
        let sent = microsoft.asked.withLock { $0 }.filter { $0.httpMethod == "POST" }
        let bodies = try sent.map { try JSONValue(parsing: String(decoding: $0.httpBody ?? Data(), as: UTF8.self)) }
        // The same number both times, so that a try that did arrive does not make another one.
        #expect(bodies.count == 2 && bodies[0] == bodies[1] && bodies[0]["transactionId"]?.stringValue?.isEmpty == false)
        #expect(bodies[0]["start"]?["timeZone"] == "America/Sao_Paulo" && bodies[0]["isOnlineMeeting"] == true)
        #expect(bodies[0]["attendees"]?.arrayValue?.first?["emailAddress"]?["address"] == "ana@acme.test")
        #expect(sent[0].url?.absoluteString.contains("AAMkMain") == true)
    }

    /// Outlook may have made it and sent the invitations, and only the answer was lost.
    @Test(arguments: [500, 502, 409]) func anEventWithoutAnAnswerKeepsItsNumber(_ status: Int) async throws {
        let microsoft = Microsoft()
        microsoft.on("/events", status, times: 1)
        microsoft.on("/events", 201, #"{"id":"n1","subject":"x","start":{"dateTime":"2026-01-22T15:00:00","timeZone":"UTC"},"end":{"dateTime":"2026-01-22T15:30:00","timeZone":"UTC"}}"#)
        let calendar = try await microsoft.calendar()
        let draft = CalendarDraft(title: "x", start: start, end: start.addingTimeInterval(1800), guests: ["ana@acme.test"])
        await #expect(throws: CalendarFailure.unconfirmed) { try await calendar.create(draft, in: nil) }
        _ = try await calendar.create(draft, in: nil)
        // Confirmed, so the same words are now another event.
        _ = try await calendar.create(draft, in: nil)
        let numbers = try microsoft.asked.withLock { $0 }.filter { $0.httpMethod == "POST" }
            .map { try JSONValue(parsing: String(decoding: $0.httpBody ?? Data(), as: UTF8.self))["transactionId"]?.stringValue }
        #expect(numbers.count == 3 && numbers[0] == numbers[1] && numbers[1] != numbers[2])
    }

    @Test func aZoneThatMicrosoftDoesNotKnowIsSentInUTC() {
        let draft = CalendarDraft(title: "x", start: start, end: start.addingTimeInterval(60))
        let body = MicrosoftEvents.body(for: draft, timeZone: .gmt, sending: .gmt, number: "1")
        #expect(body["start"] == ["dateTime": .string(GoogleCalendar.local(start, in: .gmt)), "timeZone": "UTC"])
        #expect(body["attendees"] == nil && body["isOnlineMeeting"] == nil)
    }

    @Test func waitsForAsLongAsMicrosoftAsks() async throws {
        let microsoft = Microsoft()
        microsoft.on("/me/calendars?", 429, headers: ["Retry-After": "5"], times: 1)
        #expect(try await microsoft.calendar().accounts().first?.problem == nil)
        #expect(microsoft.waits.withLock { $0 } == [5])
        // Longer than anybody would wait is for the next time, and nothing is asked until then.
        let busy = Microsoft()
        busy.on("/me/calendars", 429, headers: ["Retry-After": "120"])
        let calendar = try await busy.calendar()
        #expect(await calendar.accounts().first?.problem != nil)
        #expect(await calendar.accounts().first?.problem != nil)
        #expect(busy.asked.withLock { $0.count } == 1 && busy.waits.withLock { $0.isEmpty })
    }

    @Test func anOldTokenIsRenewedOnceForEverybody() async throws {
        let microsoft = Microsoft(), secrets = InMemorySecretStore()
        let calendar = try await microsoft.calendar(secrets, tokens: .init(access: "old", refresh: "first", expires: start.addingTimeInterval(30)))
        _ = try await calendar.events(from: start, to: end, hidden: [])
        #expect(microsoft.tokenRequests().map { $0["refresh_token"] } == ["first"])
        #expect(microsoft.asked.withLock { $0 }.filter { $0.url?.host() == "graph.microsoft.com" }
            .allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer new" })
        let id = try #require(UUID(uuidString: calendar.id))
        let kept = try #require(secrets.secret(for: MicrosoftCalendar.secretKey(id)))
        #expect(kept.contains("next") && !kept.contains("first"))
    }

    @Test func aTokenThatWasTakenBackIsRenewedAndThenGivenUpOn() async throws {
        let microsoft = Microsoft()
        microsoft.on("/me/calendars?", 401, times: 1)
        #expect(try await microsoft.calendar().accounts().first?.problem == nil)
        #expect(microsoft.tokenRequests().count == 1)

        let gone = Microsoft()
        gone.on("/me/calendars", 401)
        gone.on("/token", 400, #"{"error":"invalid_grant","error_description":"AADSTS50173: revoked. Trace ID: 1"}"#)
        #expect(try await gone.calendar().accounts().first?.problem == ConnectionError.signInRequired.errorDescription)
    }

    @Test func offlineIsNotASignInProblem() async throws {
        let microsoft = Microsoft()
        microsoft.answers.withLock { $0.append { _ in throw URLError(.notConnectedToInternet) } }
        #expect(try await microsoft.calendar().accounts().first?.problem == CalendarSignInFailure.offline.errorDescription)
        let old = MicrosoftSignIn.Tokens(access: "old", refresh: "first", expires: start)
        #expect(try await microsoft.calendar(tokens: old).accounts().first?.problem == CalendarSignInFailure.offline.errorDescription)
    }

    @Test(arguments: [(EventReply.accepted, "accept"), (.declined, "decline"), (.tentative, "tentativelyAccept")])
    func anAnswerIsWrittenToTheOccurrence(reply: EventReply, action: String) async throws {
        let microsoft = Microsoft(), calendar = try await microsoft.calendar()
        let event = CalendarEvent(id: "AAMkSeries=@AAMk/Occ1=", title: "", start: start, end: end, accountID: calendar.id, calendarID: "\(calendar.id)/AAMkMain=")
        try await calendar.reply(reply, to: event)
        let request = try #require(microsoft.asked.withLock { $0.last })
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://graph.microsoft.com/v1.0/me/events/AAMk%2FOcc1%3D/\(action)")
        #expect(try JSONValue(parsing: String(decoding: request.httpBody ?? Data(), as: UTF8.self)) == ["sendResponse": true])
    }

    @Test func whoAsksForNoAnswerGetsNone() async throws {
        let microsoft = Microsoft(), calendar = try await microsoft.calendar()
        microsoft.on("/accept", 400, #"{"error":{"code":"ErrorInvalidRequest"}}"#, times: 1)
        let event = CalendarEvent(id: "a@b", title: "", start: start, end: end)
        try await calendar.reply(.accepted, to: event)
        #expect(microsoft.asked.withLock { $0.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) } } == [#"{"sendResponse":true}"#, #"{"sendResponse":false}"#])
        microsoft.on("/decline", 403)
        await #expect(throws: (any Error).self) { try await calendar.reply(.declined, to: event) }
    }
}

private actor SavedAccounts: CalendarAccountsRepository {
    private(set) var all: [SavedCalendarAccount]
    var resists = false
    init(_ all: [SavedCalendarAccount] = []) { self.all = all }
    func accounts() -> [SavedCalendarAccount] { all }
    func save(_ account: SavedCalendarAccount) throws {
        if resists { throw CocoaError(.fileWriteUnknown) }
        all.append(account)
    }
    func delete(id: UUID) throws {
        if resists { throw CocoaError(.fileWriteUnknown) }
        all.removeAll { $0.id == id }
    }
    func resist(_ resists: Bool) { self.resists = resists }
}

private final class Secrets: SecretStore {
    let values = MutexBox<[String: String]>([:])
    func secret(for key: String) -> String? { values.withLock { $0[key] } }
    func setSecret(_ value: String?, for key: String) { values.withLock { $0[key] = value } }
}

@Suite struct OwnCalendarsTests {
    private struct Rig {
        var calendars: OwnCalendars
        var saved: SavedAccounts
        var secrets: Secrets
        var microsoft: Microsoft
        var harness: Harness
    }

    private func rig(_ saved: [SavedCalendarAccount] = [], query: String = "code=c", service: FakeService = FakeService([])) -> Rig {
        let microsoft = Microsoft { page in
            let items = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let values = items.reduce(into: [String: String]()) { $0[$1.name] = $1.value }
            guard let redirect = values["redirect_uri"]?.replacingOccurrences(of: "localhost", with: "127.0.0.1"),
                  let url = URL(string: "\(redirect)/?\(query)&state=\(values["state"] ?? "")")
            else { return }
            let session = URLSession(configuration: .ephemeral)
            _ = try? await session.data(from: url)
            session.finishTasksAndInvalidate()
        }
        let repository = SavedAccounts(saved), secrets = Secrets(), harness = Harness(opener: .fake(service), attempts: 1)
        let calendars = OwnCalendars(
            registration: CalendarRegistration(google: "g.apps.googleusercontent.com", googleSecret: "GOCSPX-x", microsoft: "m"),
            connections: harness.manager, repository: repository, secrets: secrets,
            openURL: { url in Task { await microsoft.browser(url) } }, send: microsoft.send
        )
        return Rig(calendars: calendars, saved: repository, secrets: secrets, microsoft: microsoft, harness: harness)
    }

    @Test func whatIsNotRegisteredIsNotOffered() {
        #expect(CalendarRegistration(info: ["NocthlyMicrosoftClientID": "", "NocthlyGoogleClientID": "$(GOOGLE_CLIENT_ID)"]).google.isEmpty)
        #expect(CalendarRegistration(info: ["NocthlyMicrosoftClientID": " abc "]).microsoft == "abc")
        let harness = Harness(opener: .fake(FakeService([])))
        func routes(_ registration: CalendarRegistration) -> [CalendarAccount.Route] {
            OwnCalendars(
                registration: registration, connections: harness.manager, repository: SavedAccounts(), secrets: harness.secrets, openURL: { _ in }
            ).routes
        }
        #expect(routes(CalendarRegistration()) == [])
        #expect(routes(CalendarRegistration(microsoft: "m")) == [.outlook])
        #expect(routes(CalendarRegistration(google: "g", microsoft: "m")) == [.google, .outlook])
    }

    @Test func aMicrosoftAccountIsAddedOnceAndRemovedWithItsTokens() async throws {
        let rig = rig(), changes = rig.calendars.changes()
        let id = try await rig.calendars.signIn(.outlook, again: nil)
        for await _ in changes { break }
        #expect(await rig.saved.all.map(\.name) == ["Luiza@example.com"])
        #expect(await rig.calendars.sources().map(\.id) == [id])
        let key = MicrosoftCalendar.secretKey(try #require(UUID(uuidString: id)))
        #expect(rig.secrets.secret(for: key) != nil)

        // The same person again: new tokens, and not a second account.
        #expect(try await rig.calendars.signIn(.outlook, again: nil) == id)
        #expect(await rig.saved.all.count == 1)

        await rig.saved.resist(true)
        await #expect(throws: CocoaError.self) { try await rig.calendars.remove(id) }
        #expect(await rig.calendars.sources().count == 1)
        await rig.saved.resist(false)
        try await rig.calendars.remove(id)
        #expect(await rig.calendars.sources().isEmpty)
        #expect(await rig.saved.all.isEmpty)
        #expect(rig.secrets.secret(for: key) == nil)
    }

    @Test func anAccountThatCouldNotBeKeptLeavesNoTokens() async throws {
        let rig = rig()
        await rig.saved.resist(true)
        await #expect(throws: CocoaError.self) { try await rig.calendars.signIn(.outlook, again: nil) }
        #expect(await rig.calendars.sources().isEmpty)
        #expect(rig.secrets.values.withLock { $0.isEmpty })
    }

    @Test func theAccountsComeBackWithTheApp() async throws {
        let account = SavedCalendarAccount(route: .outlook, name: "luiza@example.com"), rig = rig([account])
        #expect(await rig.calendars.sources().map(\.id) == [account.id.uuidString])
        // Its tokens are gone: the person signs in again, and it is the same account.
        #expect(await rig.calendars.sources().first?.accounts().first?.problem == ConnectionError.signInRequired.errorDescription)
        #expect(try await rig.calendars.signIn(.outlook, again: account.id.uuidString) == account.id.uuidString)
        #expect(await rig.calendars.sources().first?.accounts().first?.problem == nil)
        try await rig.calendars.removeAll()
        #expect(await rig.saved.all.isEmpty)
    }

    @Test func aGoogleAccountIsAConnectionLikeTheOthers() async throws {
        let rig = rig(service: FakeService([.fake("list_calendars", readOnly: true)]))
        let id = try await rig.calendars.signIn(.google, again: nil)
        let saved = try #require(await rig.harness.repository.saved.first)
        #expect(saved.id.uuidString == id && saved.catalogID == "google-calendar" && saved.isEnabled)
        guard case .oauthClient("g.apps.googleusercontent.com", let scopes) = saved.auth else { return #expect(Bool(false)) }
        #expect(scopes.contains { $0.hasSuffix("/calendar.events") })
        #expect(await rig.calendars.sources().map(\.id) == [id])
        try await rig.calendars.remove(id)
        #expect(await rig.harness.repository.saved.isEmpty)
    }

    @Test func aGoogleAccountThatDidNotWorkIsNotKept() async throws {
        let service = FakeService([])
        await service.failNext([ConnectionError.signInRefused(nil)])
        let rig = rig(service: service)
        await #expect(throws: CalendarSignInFailure.failed(ConnectionError.signInRefused(nil).localizedDescription)) {
            try await rig.calendars.signIn(.google, again: nil)
        }
        #expect(await rig.harness.repository.saved.isEmpty)
    }
}
