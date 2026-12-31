import Foundation
import NocthlyCore

/// The connections to Google Calendar, each one an account of the agenda. Its events are read with the tools of Google's own
/// server, which only read, so nobody is asked each time.
public final class GoogleCalendars: CalendarSources {
    static let catalogID = "google-calendar"

    private let connections: any ConnectionManaging
    /// The list of calendars hardly changes, and every reading needs it.
    fileprivate let lists = MutexBox<[UUID: (calendars: [GoogleEvents.Calendar], time: ContinuousClock.Instant)]>([:])

    public init(connections: any ConnectionManaging) { self.connections = connections }

    public func sources() async -> [any CalendarSource] {
        await connections.currentStates().filter(Self.isCalendar).map { GoogleCalendar(state: $0, connections: connections, list: self) }
    }

    public func refresh() async { lists.withLock { $0 = [:] } }

    /// Google's own server and no other that took its name: what it says is read without asking.
    private static func isCalendar(_ state: ConnectionState) -> Bool {
        state.config.catalogID == catalogID && state.config.isEnabled && ConnectionCatalog.isTrusted(state.config)
    }

    /// Connections change all the time, and only these matter here.
    public func changes() -> AsyncStream<Void> {
        let states = connections.states()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                var last: [ConnectionState]?
                for await all in states {
                    let now = all.filter(Self.isCalendar)
                    if let last, last != now {
                        lists.withLock { $0 = [:] }
                        continuation.yield()
                    }
                    last = now
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

struct GoogleCalendar: CalendarSource {
    static let pageLimit = 20

    let state: ConnectionState
    let connections: any ConnectionManaging
    let list: GoogleCalendars
    var timeZone: @Sendable () -> TimeZone = { .current }

    var id: String { state.id.uuidString }
    var freshness: Duration { .seconds(60) }

    // MARK: Accounts

    func accounts() async -> [CalendarAccount] {
        var account = CalendarAccount(id: id, route: .google, serviceID: GoogleCalendars.catalogID, name: state.config.account ?? state.config.name)
        switch state.status {
        case .failed(let message): account.problem = message
        case .disconnected: account.problem = ConnectionError.notConnected(state.config.name).errorDescription
        case .connecting, .authorizing, .connected: break
        }
        // While it connects this waits, and the hub shows what it knew.
        guard account.problem == nil else { return [account] }
        do {
            let calendars = try await calendars(of: ready())
            let main = main(in: calendars)
            account.name = state.config.account ?? main ?? state.config.name
            account.calendars = items(calendars, main: main)
        } catch {
            account.problem = error.localizedDescription
        }
        return [account]
    }

    private func main(in calendars: [GoogleEvents.Calendar]) -> String? {
        calendars.first { $0.id == state.config.account }?.id ?? GoogleEvents.address(in: calendars)
    }

    private func items(_ calendars: [GoogleEvents.Calendar], main: String?) -> [CalendarAccount.Item] {
        zip(calendars, GoogleEvents.colors(of: calendars, main: main)).map { .init(id: "\(id)/\($0.id)", name: $0.name, colorHex: $1) }
    }

    private func calendars(of state: ConnectionState) async throws -> [GoogleEvents.Calendar] {
        if let known = list.known(state.id) { return known }
        let calendars = try await pages("list_calendars", ["pageSize": 250], of: state).flatMap(GoogleEvents.calendars)
        list.keep(calendars, of: state.id)
        return calendars
    }

    // MARK: Events

    func events(from start: Date, to end: Date, hidden: Set<String>) async throws -> [CalendarEvent] {
        let state = try await ready(), calendars = try await calendars(of: state), main = main(in: calendars)
        let zone = timeZone(), canReply = tool("respond_to_event", of: state) != nil
        let shown = zip(calendars, items(calendars, main: main)).filter { !hidden.contains($1.id) }
        return try await withThrowingTaskGroup(of: [CalendarEvent].self) { group in
            var waiting = shown[...], events: [CalendarEvent] = []
            func next() {
                guard let (calendar, item) = waiting.popFirst() else { return }
                group.addTask {
                    let pages: [JSONValue]
                    do {
                        pages = try await self.pages("list_events", [
                            "calendarId": .string(calendar.id), "pageSize": 250, "orderBy": "startTime", "timeZone": .string(zone.identifier),
                            "startTime": .string(Self.local(start, in: zone)), "endTime": .string(Self.local(end, in: zone)),
                        ], of: state)
                    } catch is Refusal where shown.count > 1 && calendar.id != (main ?? shown.first?.0.id) {
                        // Somebody no longer shares theirs. The rest is right.
                        return []
                    }
                    return pages.flatMap { page in
                        // In the calendar of a colleague the answer would be theirs.
                        let isOwn = main.map { $0 == calendar.id } ?? (!calendar.isShared && page["accessRole"]?.stringValue == "owner")
                        return GoogleEvents.events(
                            page, in: item, of: id, canReply: canReply && isOwn,
                            period: DateInterval(start: start, end: max(start, end)), timeZone: zone
                        )
                    }
                }
            }
            for _ in 0..<4 { next() }
            while let found = try await group.next() {
                events += found
                next()
            }
            return events
        }
    }

    /// The tool wants the time of the person, and the zone apart.
    static func local(_ date: Date, in timeZone: TimeZone) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day().time(includingFractionalSeconds: false))
    }

    func reply(_ reply: EventReply, to event: CalendarEvent) async throws {
        guard let status = GoogleEvents.status(of: reply), let calendar = event.calendarID?.dropFirst(id.count + 1),
              let eventID = event.id.split(separator: "@").last
        else { throw CalendarFailure.accountGone }
        let state = try await ready()
        guard let tool = tool("respond_to_event", of: state) else { throw ConnectionError.toolUnavailable("respond_to_event") }
        // The person has just pressed the button: that is the approval.
        _ = try await call(tool, ["eventId": .string(String(eventID)), "calendarId": .string(String(calendar)), "responseStatus": .string(status)])
    }

    func create(_ draft: CalendarDraft, in calendarID: String?) async throws -> CalendarEvent {
        let state = try await ready(), zone = timeZone()
        guard let tool = tool("create_event", of: state) else { throw ConnectionError.toolUnavailable("create_event") }
        let calendars = (try? await calendars(of: state)) ?? [], main = main(in: calendars)
        let known = zip(calendars, items(calendars, main: main))
        let calendar = known.first { calendarID == nil ? $0.0.id == main : $0.1.id == calendarID }
        guard calendarID == nil || calendar != nil else { throw CalendarFailure.accountGone }
        var arguments: [String: JSONValue] = [
            "summary": .string(draft.title), "startTime": .string(Self.local(draft.start, in: zone)), "endTime": .string(Self.local(draft.end, in: zone)),
            "timeZone": .string(zone.identifier),
        ]
        // Without one, Google takes the main calendar.
        if let calendarID = calendar?.0.id { arguments["calendarId"] = .string(calendarID) }
        if draft.isAllDay { arguments["allDay"] = true }
        if !draft.guests.isEmpty {
            // The list of addresses is the older way.
            if tool.inputSchema["properties"]?["attendees"] != nil {
                arguments["attendees"] = .array(draft.guests.map { ["email": .string($0)] })
            } else {
                arguments["attendeeEmails"] = .array(draft.guests.map(JSONValue.string))
            }
        }
        if let location = draft.location { arguments["location"] = .string(location) }
        if let notes = draft.notes { arguments["description"] = .string(notes) }
        if draft.wantsCall { arguments["addGoogleMeetUrl"] = true }
        // The person approved the event before it came here.
        let made = try await call(tool, arguments)
        let item = calendar?.1 ?? .init(id: "\(id)/primary", name: state.config.account ?? state.config.name, colorHex: "#039BE5")
        let event = GoogleEvents.events(
            ["events": [made]], in: item, of: id, canReply: false, period: DateInterval(start: draft.start, end: max(draft.start, draft.end)), timeZone: zone
        ).first
        // Google made it, whatever it answered.
        return event ?? CalendarEvent(
            id: UUID().uuidString, title: draft.title, start: draft.start, end: draft.end, isAllDay: draft.isAllDay, calendarName: item.name,
            colorHex: item.colorHex, attendees: draft.guests, location: draft.location, accountID: id, calendarID: item.id
        )
    }

    // MARK: Tools

    /// What a tool said instead of what was asked.
    private struct Refusal: LocalizedError {
        var reason: String
        var errorDescription: String? { reason.isEmpty ? L("O Google Agenda não respondeu.", "Google Calendar did not answer.") : reason }
    }

    /// The connection once it is open. One that is still connecting is worth waiting for: the hub does not.
    private func ready() async throws -> ConnectionState {
        for await states in connections.states() {
            guard let now = states.first(where: { $0.id == state.id }) else { throw CalendarFailure.accountGone }
            switch now.status {
            case .connected: return now
            case .failed(let message): throw CalendarSignInFailure.failed(message)
            case .disconnected: throw ConnectionError.notConnected(now.config.name)
            case .connecting, .authorizing: continue
            }
        }
        throw CancellationError()
    }

    private func tool(_ name: String, of state: ConnectionState) -> ToolDescriptor? {
        guard state.config.policies[name] != .block else { return nil }
        return state.tools.first { if case .connection(_, name) = $0.origin { true } else { false } }
    }

    private func pages(_ name: String, _ arguments: [String: JSONValue], of state: ConnectionState) async throws -> [JSONValue] {
        // Read without asking, so it has to be one that only reads.
        guard let tool = tool(name, of: state), (tool.declaredAccess ?? tool.access) == .read else { throw ConnectionError.toolUnavailable(name) }
        var pages: [JSONValue] = [], arguments = arguments, seen: Set<String> = []
        while pages.count < Self.pageLimit {
            let page = try await call(tool, arguments)
            pages.append(page)
            guard let next = page["nextPageToken"]?.stringValue, !next.isEmpty, seen.insert(next).inserted else { break }
            arguments["pageToken"] = .string(next)
        }
        return pages
    }

    private func call(_ tool: ToolDescriptor, _ arguments: [String: JSONValue]) async throws -> JSONValue {
        let result = try await connections.call(ToolCall(id: UUID().uuidString, name: tool.name, arguments: .object(arguments)))
        guard !result.isError else {
            let reason = result.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            throw Refusal(reason: String(reason.prefix(200)))
        }
        // Empty lists are left out of the answer, and then there is nothing in it.
        return Payload(result).json ?? .object([:])
    }
}

private extension GoogleCalendars {
    func known(_ id: UUID) -> [GoogleEvents.Calendar]? {
        lists.withLock { lists in
            lists[id].flatMap { .now - $0.time < .seconds(900) ? $0.calendars : nil }
        }
    }

    func keep(_ calendars: [GoogleEvents.Calendar], of id: UUID) { lists.withLock { $0[id] = (calendars, .now) } }
}
