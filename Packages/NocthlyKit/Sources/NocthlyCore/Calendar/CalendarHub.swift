import Foundation

/// The calendar of the app: every account at once, those of the Mac and those that were signed in to here.
///
/// It asks nothing by itself. What an account answered is kept, so that one that is slow or out of reach neither holds
/// the agenda nor takes its events away.
public actor CalendarHub: CalendarService {
    private struct Question: Hashable {
        var range: DateInterval
        var hidden: Set<String>
    }

    private struct Answer {
        var question: Question
        var events: [CalendarEvent]
        var time = ContinuousClock.now
        /// It came when nobody was waiting any more, and whoever is told of it asks again.
        var isLate = false
        var isOld = false
    }

    private struct Request {
        var id = UUID()
        var task: Task<Result<[CalendarEvent], any Error>, Never>
        var isLate = false
    }

    /// What is known of one source.
    private struct Shelf {
        var answers: [Answer] = []
        var requests: [Question: Request] = [:]
        var problem: String?
        var accounts: [CalendarAccount] = []
        var areAccountsLate = false
    }

    private let mac: (any CalendarSources)?
    private let own: [any CalendarSources]
    private let lists: [any CalendarSources]
    private let patience: Duration
    private let hidden: @Sendable () -> Set<String>
    private let now: @Sendable () -> Date
    private let remind: @Sendable (String, String?, Date?) async throws -> Void
    private let broadcaster = ChangeBroadcaster<Void>()

    private var shelves: [String: Shelf] = [:]
    /// When the person declined an event here. It stays a while, so that they can see it and change their mind.
    private var declined: [CalendarEvent.Invitation: Date] = [:]
    private var listening: [Task<Void, Never>] = []

    /// - Parameters:
    ///   - mac: the accounts of the Mac.
    ///   - own: the ones that were signed in to here.
    ///   - patience: how long one source may hold what the others already answered.
    public init(
        mac: (any CalendarSources)?, own: [any CalendarSources], patience: Duration = .milliseconds(1500),
        hidden: @escaping @Sendable () -> Set<String>, now: @escaping @Sendable () -> Date = { .now },
        remind: @escaping @Sendable (String, String?, Date?) async throws -> Void
    ) {
        self.mac = mac
        self.own = own
        lists = (mac.map { [$0] } ?? []) + own
        self.patience = patience
        self.hidden = hidden
        self.now = now
        self.remind = remind
    }

    deinit { for task in listening { task.cancel() } }

    // MARK: Events

    public func events(from start: Date, to end: Date) async throws -> [CalendarEvent] {
        try await events(from: start, to: end, patience: patience)
    }

    public func events(from start: Date, to end: Date, patience: Duration) async throws -> [CalendarEvent] {
        guard start < end else { return [] }
        listen()
        let question = Question(range: Self.days(from: start, to: end), hidden: hidden())
        let sources = await allSources()
        let answers = await withTaskGroup(of: Result<Found, any Error>.self) { group in
            for source in sources { group.addTask { await self.read(source, question, patience: patience) } }
            var answers: [Result<Found, any Error>] = []
            for await answer in group { answers.append(answer) }
            return answers
        }
        try Task.checkCancellation()
        let found = answers.compactMap { try? $0.get() }
        if found.isEmpty, case .failure(let error)? = answers.first { throw error }

        // The order of the sources and not that of the answers, so that the same copy of a meeting stays every time.
        let order = Dictionary(sources.enumerated().map { ($1.id, $0) }) { first, _ in first }
        let events = found.sorted { (order[$0.source] ?? 0) < (order[$1.source] ?? 0) }.flatMap(\.events)
        let limit = now().addingTimeInterval(-Self.regret)
        declined = declined.filter { $0.value > limit }
        let shown = events.filter { event in event.touches(start, end) && !(event.calendarID.map(question.hidden.contains) ?? false) }
        // Of two copies that were declined, the one that was declined here is the one to change one's mind on.
        let recent = shown.filter { declined[$0.invitation] != nil }, others = shown.filter { declined[$0.invitation] == nil }
        return EventJoin.joined(recent + others).filter { $0.reply != .declined || declined[$0.invitation] != nil }
    }

    /// Whole days, so that what was read for one screen serves the next one.
    private static func days(from start: Date, to end: Date) -> DateInterval {
        let calendar = Calendar.current, last = calendar.startOfDay(for: end)
        let next = last == end ? end : calendar.date(byAdding: .day, value: 1, to: last) ?? end
        return DateInterval(start: min(calendar.startOfDay(for: start), start), end: max(next, end))
    }

    private typealias Found = (source: String, events: [CalendarEvent])

    private func read(_ source: any CalendarSource, _ question: Question, patience: Duration) async -> Result<Found, any Error> {
        if let answer = fresh(source, question) { return .success((source.id, answer.events)) }
        let result = await waited(for: task(source, question), atMost: patience)
        if let result, case .success(let events) = result { return .success((source.id, events)) }
        if result == nil, !Task.isCancelled { shelves[source.id]?.requests[question]?.isLate = true }
        if let kept = kept(source, question) { return .success((source.id, kept.events)) }
        // Slow is not broken: the rest of the agenda is right, and this one tells when it is here.
        guard let result, case .failure(let error) = result else { return .success((source.id, [])) }
        return .failure(error)
    }

    /// Two screens that ask the same thing wait for the same answer.
    private func task(_ source: any CalendarSource, _ question: Question) -> Task<Result<[CalendarEvent], any Error>, Never> {
        if let request = shelves[source.id]?.requests[question] { return request.task }
        let id = UUID()
        let task = Task { [weak self] in
            let result: Result<[CalendarEvent], any Error>
            do {
                result = .success(try await source.events(from: question.range.start, to: question.range.end, hidden: question.hidden))
            } catch {
                result = .failure(error)
            }
            await self?.keep(result, of: source.id, for: question, id: id)
            return result
        }
        shelves[source.id, default: Shelf()].requests[question] = Request(id: id, task: task)
        return task
    }

    private func keep(_ result: Result<[CalendarEvent], any Error>, of source: String, for question: Question, id: UUID) {
        // The account was removed meanwhile, or something changed and it is being asked again.
        guard var shelf = shelves[source], let request = shelf.requests[question], request.id == id else { return }
        shelf.requests[question] = nil
        switch result {
        case .success(let events):
            shelf.problem = nil
            shelf.answers.removeAll { question.range.covers($0.question.range) && question.hidden.isSubset(of: $0.question.hidden) }
            shelf.answers.insert(Answer(question: question, events: events, isLate: request.isLate), at: 0)
            shelf.answers = Array(shelf.answers.prefix(8))
        case .failure(let error):
            shelf.problem = error.localizedDescription
        }
        shelves[source] = shelf
        // Not for a failure: whoever is told asks again, and it would never end.
        if request.isLate, case .success = result { broadcaster.send(()) }
    }

    private func fresh(_ source: any CalendarSource, _ question: Question) -> Answer? {
        let time = ContinuousClock.now
        return shelves[source.id]?.answers.first { answer in
            let limit = answer.isLate ? max(source.freshness, .seconds(30)) : source.freshness
            return !answer.isOld && time - answer.time < limit && answer.question.range.covers(question.range)
                && answer.question.hidden.isSubset(of: question.hidden)
        }
    }

    /// The last good answer about these days, or about part of them.
    private func kept(_ source: any CalendarSource, _ question: Question) -> Answer? {
        let answers = shelves[source.id]?.answers.filter { $0.question.range.intersects(question.range) } ?? []
        return answers.first { $0.question.range.covers(question.range) } ?? answers.first
    }

    /// `nil` when it took too long, or when whoever asked is gone. The task goes on.
    private func waited<Value: Sendable>(for task: Task<Value, Never>, atMost limit: Duration) async -> Value? {
        let (values, continuation) = AsyncStream.makeStream(of: Value?.self)
        let answer = Task { continuation.yield(await task.value) }
        let timer = Task {
            try? await Task.sleep(for: limit)
            continuation.yield(nil)
        }
        defer {
            answer.cancel()
            timer.cancel()
        }
        for await value in values { return value }
        return nil
    }

    // MARK: Accounts

    public func accounts() async -> [CalendarAccount] {
        listen()
        let sources = await allSources()
        let found = await withTaskGroup(of: (String, [CalendarAccount]).self) { group in
            for source in sources { group.addTask { (source.id, await self.accounts(of: source)) } }
            var found: [String: [CalendarAccount]] = [:]
            for await (id, accounts) in group { found[id] = accounts }
            return found
        }
        return sources.flatMap { found[$0.id] ?? [] }
    }

    private func accounts(of source: any CalendarSource) async -> [CalendarAccount] {
        let task = Task { [weak self] in
            let accounts = await source.accounts()
            await self?.keep(accounts, of: source.id)
            return accounts
        }
        let found = await waited(for: task, atMost: patience)
        if found == nil, !Task.isCancelled { shelves[source.id, default: Shelf()].areAccountsLate = true }
        var accounts = found ?? shelves[source.id]?.accounts ?? []
        // Of the many accounts of the Mac, nobody says which one it was.
        if accounts.count == 1, accounts[0].problem == nil { accounts[0].problem = shelves[source.id]?.problem }
        return accounts
    }

    private func keep(_ accounts: [CalendarAccount], of source: String) {
        var shelf = shelves[source] ?? Shelf()
        let isNews = shelf.areAccountsLate && shelf.accounts != accounts
        (shelf.accounts, shelf.areAccountsLate) = (accounts, false)
        shelves[source] = shelf
        if isNews { broadcaster.send(()) }
    }

    public func refresh() async {
        for list in lists { await list.refresh() }
    }

    public func refreshMac() async { await mac?.refresh() }

    public func hasOwnAccounts() async -> Bool {
        for list in own where await !list.sources().isEmpty { return true }
        return false
    }

    public func forgetProblem(of accountID: String) async { startAnew(accountID) }

    private func startAnew(_ accountID: String) {
        guard var shelf = shelves[accountID] else { return }
        shelf.problem = nil
        for index in shelf.accounts.indices { shelf.accounts[index].problem = nil }
        for index in shelf.answers.indices { shelf.answers[index].isOld = true }
        // What is being asked may still be asked with the old sign-in.
        shelf.requests = [:]
        shelves[accountID] = shelf
    }

    private func allSources() async -> [any CalendarSource] {
        var all: [any CalendarSource] = []
        for list in lists { all += await list.sources() }
        let ids = Set(all.map(\.id))
        shelves = shelves.filter { ids.contains($0.key) }
        return all
    }

    // MARK: Answering

    public func reply(_ reply: EventReply, to event: CalendarEvent) async throws {
        guard let source = await allSources().first(where: { $0.id == event.accountID }) else { throw CalendarFailure.accountGone }
        let task = Task { [weak self] () -> Result<Void, any Error> in
            do {
                try await source.reply(reply, to: event)
                await self?.replied(reply, to: event, at: source.id)
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        // One that arrives after this is still taken, and told.
        guard let result = await waited(for: task, atMost: .seconds(25)) else { throw CalendarFailure.tooSlow }
        try result.get()
    }

    private func replied(_ reply: EventReply, to event: CalendarEvent, at id: String) {
        for index in shelves[id]?.answers.indices ?? 0..<0 {
            guard let place = shelves[id]?.answers[index].events.firstIndex(where: { $0.id == event.id }) else { continue }
            shelves[id]?.answers[index].events[place].reply = reply
        }
        declined[event.invitation] = reply == .declined ? now() : nil
        broadcaster.send(())
    }

    /// How long an event that was declined here stays.
    static let regret: TimeInterval = 120

    // MARK: Creating

    public func create(_ draft: CalendarDraft, in place: String?) async throws -> CalendarEvent {
        let (source, calendarID) = try await target(of: draft, named: place)
        let task = Task { [weak self] () -> Result<CalendarEvent, any Error> in
            do {
                let event = try await source.create(draft, in: calendarID)
                await self?.created(at: source.id)
                return .success(event)
            } catch {
                return .failure(error)
            }
        }
        guard let result = await waited(for: task, atMost: .seconds(40)) else { throw CalendarFailure.unconfirmed }
        return try result.get()
    }

    /// The one that was named, or the first account that works: one that was signed in to here can invite people, those of
    /// the Mac cannot.
    private func target(of draft: CalendarDraft, named place: String?) async throws -> (any CalendarSource, String?) {
        let sources = await allSources(), macID = await mac?.sources().first?.id
        var found: [(source: any CalendarSource, accounts: [CalendarAccount])] = []
        for source in sources { found.append((source, await accounts(of: source))) }
        let isMac = { (source: any CalendarSource) in source.id == macID }
        found = found.filter { !isMac($0.source) } + found.filter { isMac($0.source) }
        guard !found.isEmpty else { throw CalendarFailure.nowhereToCreate }
        if let place = place?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
            let isNamed = { (name: String) in name.compare(place, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            var named: [(any CalendarSource, String?)] = []
            for (source, accounts) in found {
                for account in accounts {
                    if let item = account.calendars.first(where: { isNamed($0.name) || $0.id == place }) { named.append((source, item.id)) }
                    // The Mac has many accounts in one source, and knows which calendar of that one takes events.
                    else if isNamed(account.name) { named.append((source, isMac(source) ? account.id : nil)) }
                }
            }
            guard let first = named.first(where: { draft.guests.isEmpty || !isMac($0.0) }) else {
                throw named.isEmpty ? CalendarFailure.noSuchCalendar(place) : .cannotInvite
            }
            return first
        }
        let working = found.first { found in !found.accounts.contains { $0.problem != nil } } ?? found[0]
        guard draft.guests.isEmpty || !isMac(working.source) else { throw CalendarFailure.cannotInvite }
        return (working.source, nil)
    }

    private func created(at id: String) {
        startAnew(id)
        broadcaster.send(())
    }

    // MARK: Reminders

    public func addReminder(title: String, notes: String?, due: Date?) async throws { try await remind(title, notes, due) }

    // MARK: Changes

    public nonisolated func changes() -> AsyncStream<Void> {
        Task { await self.listen() }
        return broadcaster.stream()
    }

    private func listen() {
        guard listening.isEmpty else { return }
        listening = lists.map { list in
            let changes = list.changes()
            return Task { [weak self] in
                for await _ in changes { await self?.changed(list) }
            }
        }
    }

    private func changed(_ list: any CalendarSources) async {
        for source in await list.sources() { startAnew(source.id) }
        broadcaster.send(())
    }
}

extension CalendarEvent {
    /// Google gives the same `id` to the copies of every guest, and here two of the guests can be the person.
    struct Invitation: Hashable {
        var account: String?
        var event: CalendarEvent.ID
    }

    var invitation: Invitation { Invitation(account: accountID, event: id) }

    /// One that ends when the period starts is not in it, unless it lasts no time.
    func touches(_ start: Date, _ end: Date) -> Bool { self.start < end && (self.end > start || (self.start == self.end && self.start >= start)) }
}

private extension DateInterval {
    func covers(_ other: DateInterval) -> Bool { start <= other.start && end >= other.end }
}
