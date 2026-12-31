import Foundation
import NocthlyCore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The calendar of one Microsoft account, of a person or of a company, through Microsoft Graph.
actor MicrosoftCalendar: CalendarSource {
    /// More would be refused: "four concurrent requests" of an app in a mailbox. The person may be answering an invitation too.
    /// https://learn.microsoft.com/graph/throttling-limits#outlook-service-limits
    static let requestLimit = 3
    static let pageLimit = 20
    /// Microsoft says how long to wait. Longer than this is for the next time.
    static let patience: TimeInterval = 8

    nonisolated let id: String
    nonisolated var freshness: Duration { .seconds(60) }

    private let account: SavedCalendarAccount
    private let signIn: MicrosoftSignIn
    private let secrets: any SecretStore
    private let timeZone: @Sendable () -> TimeZone
    private let wait: @Sendable (TimeInterval) async throws -> Void

    private var tokens: MicrosoftSignIn.Tokens?
    private var renewal: Task<MicrosoftSignIn.Tokens, any Error>?
    private var calendars: (list: [MicrosoftEvents.Calendar], time: ContinuousClock.Instant)?
    private var pause: Date?
    /// What was asked for and not confirmed, with its number.
    private var unconfirmed: (draft: CalendarDraft, number: String)?
    private var isClosed = false

    init(
        _ account: SavedCalendarAccount, signIn: MicrosoftSignIn, secrets: any SecretStore, timeZone: @escaping @Sendable () -> TimeZone = { .current },
        wait: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) {
        id = account.id.uuidString
        self.account = account
        self.signIn = signIn
        self.secrets = secrets
        self.timeZone = timeZone
        self.wait = wait
    }

    static func secretKey(_ id: UUID) -> String { "calendar.\(id.uuidString).tokens" }

    /// New ones, after the person signed in again.
    func use(_ tokens: MicrosoftSignIn.Tokens) throws {
        renewal?.cancel()
        renewal = nil
        try keep(tokens)
    }

    /// The account is being removed: a renewal on its way must not bring its tokens back.
    func close() {
        isClosed = true
        renewal?.cancel()
        tokens = nil
    }

    func forget() { calendars = nil }

    // MARK: Calendars

    func accounts() async -> [CalendarAccount] {
        var account = CalendarAccount(id: id, route: .outlook, serviceID: "outlook", name: account.name)
        do {
            account.calendars = try await list().map(item)
        } catch {
            account.problem = error.localizedDescription
        }
        return [account]
    }

    private nonisolated func item(_ calendar: MicrosoftEvents.Calendar) -> CalendarAccount.Item {
        .init(id: "\(id)/\(calendar.id)", name: calendar.name, colorHex: calendar.colorHex)
    }

    private func list() async throws -> [MicrosoftEvents.Calendar] {
        if let calendars, .now - calendars.time < .seconds(900) { return calendars.list }
        let list = try await pages("/me/calendars", ["$top": "100", "$select": "id,name,color,hexColor,isDefaultCalendar,owner"])
            .flatMap(MicrosoftEvents.calendars).sorted { $0.isMain && !$1.isMain }
        calendars = (list, .now)
        return list
    }

    // MARK: Events

    func events(from start: Date, to end: Date, hidden: Set<String>) async throws -> [CalendarEvent] {
        let zone = timeZone()
        var waiting = try await list().filter { !hidden.contains(item($0).id) }[...], events: [CalendarEvent] = []
        let query = [
            "startDateTime": start.formatted(.iso8601), "endDateTime": end.formatted(.iso8601), "$orderby": "start/dateTime", "$top": "100",
            "$select": MicrosoftEvents.fields.joined(separator: ","),
        ]
        while !waiting.isEmpty {
            let some = waiting.prefix(Self.requestLimit)
            waiting = waiting.dropFirst(Self.requestLimit)
            try await withThrowingTaskGroup(of: [CalendarEvent].self) { group in
                for calendar in some {
                    group.addTask {
                        // Occurrences come one by one, each with its own time.
                        let pages: [JSONValue]
                        do {
                            pages = try await self.days("/me/calendars/\(Self.escaped(calendar.id))/calendarView", query, timeZone: zone)
                        } catch let error as Refusal where !calendar.isMain && [403, 404].contains(error.status) {
                            // Somebody no longer shares theirs. The rest is right.
                            return []
                        }
                        let isOwn = calendar.isMain || calendar.owner == nil || calendar.owner == self.account.name.lowercased()
                        return pages.flatMap {
                            MicrosoftEvents.events($0, in: self.item(calendar), of: self.id, canReply: isOwn, timeZone: zone, me: self.account.name)
                        }
                    }
                }
                for try await found in group { events += found }
            }
        }
        return events
    }

    /// Times come in UTC, each saying so, when Microsoft does not know the zone of this Mac.
    private func days(_ path: String, _ query: [String: String], timeZone: TimeZone) async throws -> [JSONValue] {
        do {
            return try await pages(path, query, timeZone: timeZone)
        } catch let error as Refusal where error.status == 400 {
            return try await pages(path, query)
        }
    }

    func reply(_ reply: EventReply, to event: CalendarEvent) async throws {
        guard let action = MicrosoftEvents.action(for: reply), let eventID = event.id.split(separator: "@").last else { throw CalendarFailure.accountGone }
        let path = "/me/events/\(Self.escaped(String(eventID)))/\(action)"
        do {
            _ = try await request(path, body: ["sendResponse": true])
        } catch let error as Refusal where error.status == 400 {
            // Whoever invites can ask for no answers. Then it is only written down here.
            _ = try await request(path, body: ["sendResponse": false])
        }
    }

    func create(_ draft: CalendarDraft, in calendarID: String?) async throws -> CalendarEvent {
        let zone = timeZone(), list = try await list()
        guard let calendar = calendarID == nil ? list.first : list.first(where: { item($0).id == calendarID }) else { throw CalendarFailure.accountGone }
        let path = "/me/calendars/\(Self.escaped(calendar.id))/events"
        // The same number for every try, also when the person asks again, so that Microsoft makes it once:
        // https://learn.microsoft.com/graph/api/calendar-post-events
        let number = unconfirmed.flatMap { $0.draft == draft ? $0.number : nil } ?? UUID().uuidString
        unconfirmed = (draft, number)
        let made: JSONValue
        do {
            do {
                made = try await request(path, body: MicrosoftEvents.body(for: draft, timeZone: zone, number: number), timeZone: zone)
            } catch let error as Refusal where error.status == 400 {
                // It does not know the zone of this Mac. See `days`.
                made = try await request(path, body: MicrosoftEvents.body(for: draft, timeZone: draft.isAllDay ? zone : .gmt, sending: .gmt, number: number))
            }
        } catch CalendarSignInFailure.failed {
            throw CalendarFailure.unconfirmed
        } catch let error as Refusal where error.status == 409 || error.status >= 500 {
            throw CalendarFailure.unconfirmed
        }
        guard let event = MicrosoftEvents.events(
            ["value": [made]], in: item(calendar), of: id, canReply: true, timeZone: zone, me: account.name
        ).first else { throw CalendarFailure.unconfirmed }
        unconfirmed = nil
        return event
    }

    // MARK: Requests

    /// What Graph answered instead of what was asked.
    private struct Refusal: LocalizedError {
        var status: Int
        var code: String?

        var errorDescription: String? {
            if code == "MailboxNotEnabledForRESTAPI" || code == "MailboxNotSupportedForRESTAPI" {
                return L("Esta conta da Microsoft não tem agenda.", "This Microsoft account has no calendar.")
            }
            return switch status {
            case 403: L("Esta conta não deixa o Nocthly ver a agenda.", "This account does not let Nocthly see the calendar.")
            case 404: L("Este evento não está mais na agenda.", "This event is no longer in the calendar.")
            case 429: L("A Microsoft pediu para esperar. Tente daqui a pouco.", "Microsoft asked to wait. Try again shortly.")
            default: L("O Outlook respondeu com o erro \(status).", "Outlook answered with error \(status).")
            }
        }
    }

    private static let root = "\(MicrosoftSignIn.graph)/v1.0"
    private static func escaped(_ id: String) -> String { MicrosoftSignIn.escaped(id) }

    private func pages(_ path: String, _ query: [String: String], timeZone: TimeZone? = nil) async throws -> [JSONValue] {
        var pages: [JSONValue] = [], next: String? = "\(path)?" + MicrosoftSignIn.form(query.sorted { $0.key < $1.key }.map { ($0.key, $0.value) })
        while let address = next, pages.count < Self.pageLimit {
            let page = try await request(address, timeZone: timeZone)
            pages.append(page)
            // A whole address. The token goes to Graph and to nobody else.
            next = page["@odata.nextLink"]?.stringValue.flatMap { $0.hasPrefix(Self.root + "/") ? String($0.dropFirst(Self.root.count)) : nil }
        }
        return pages
    }

    private func request(_ address: String, body: JSONValue? = nil, timeZone: TimeZone? = nil) async throws -> JSONValue {
        guard let url = URL(string: Self.root + address) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        if let timeZone { request.setValue("outlook.timezone=\"\(timeZone.identifier)\"", forHTTPHeaderField: "Prefer") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        var refused: String?, tries = 0
        while true {
            try await waitForPause()
            let access = try await access(after: refused)
            request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
            let (data, response): (Data, HTTPURLResponse)
            do {
                (data, response) = try await signIn.send(request)
            } catch let error as URLError where error.code != .cancelled {
                throw error.isOffline ? CalendarSignInFailure.offline : .failed(L("O Outlook não respondeu.", "Outlook did not answer."))
            }
            switch response.statusCode {
            case 200..<300:
                return (try? JSONValue(parsing: String(decoding: data, as: UTF8.self))) ?? .object([:])
            case 401 where refused == nil:
                refused = access
            case 401:
                throw MicrosoftSignIn.Expired()
            case 429, 503, 504:
                // Asking again before it is time counts against the account.
                let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 2
                pause = signIn.now().addingTimeInterval(seconds)
                tries += 1
                guard tries < 3, seconds <= Self.patience else { throw Refusal(status: response.statusCode) }
            default:
                let error = (try? JSONValue(parsing: String(decoding: data, as: UTF8.self)))?["error"]
                throw Refusal(status: response.statusCode, code: error?["code"]?.stringValue)
            }
        }
    }

    private func waitForPause() async throws {
        guard let pause else { return }
        let left = pause.timeIntervalSince(signIn.now())
        guard left > 0 else { return self.pause = nil }
        guard left <= Self.patience else { throw Refusal(status: 429) }
        try await wait(left)
    }

    // MARK: Tokens

    /// - Parameter refused: one that Graph did not take, whatever its date says.
    private func access(after refused: String?) async throws -> String {
        if tokens == nil, let text = try secrets.secret(for: Self.secretKey(account.id)) {
            tokens = try? JSONDecoder().decode(MicrosoftSignIn.Tokens.self, from: Data(text.utf8))
        }
        guard !isClosed, let tokens else { throw MicrosoftSignIn.Expired() }
        if tokens.isGood(at: signIn.now()), tokens.access != refused { return tokens.access }
        // Each renewal ends the one before it, so two at once would lose the account.
        let task = renewal ?? Task { [signIn] in try await signIn.renewed(tokens) }
        renewal = task
        defer { if renewal == task { renewal = nil } }
        do {
            let new = try await task.value
            if self.tokens == tokens { try keep(new) }
            return new.access
        } catch let error as URLError where error.code != .cancelled {
            throw error.isOffline ? CalendarSignInFailure.offline : .failed(L("O login da Microsoft não respondeu.", "Microsoft's sign-in did not answer."))
        }
    }

    private func keep(_ tokens: MicrosoftSignIn.Tokens) throws {
        guard !isClosed else { return }
        self.tokens = tokens
        try secrets.setSecret(String(decoding: try JSONEncoder().encode(tokens), as: UTF8.self), for: Self.secretKey(account.id))
    }
}

extension URLError {
    var isOffline: Bool { [.notConnectedToInternet, .dataNotAllowed, .cannotFindHost, .dnsLookupFailed].contains(code) }
}
