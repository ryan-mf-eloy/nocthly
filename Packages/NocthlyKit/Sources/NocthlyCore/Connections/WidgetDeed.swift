import Foundation

/// Something the person did to a thing, on its widget. Kept with the conversation, whose tool results still show the
/// thing as it was.
public struct WidgetDeed: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    /// With the arguments that were sent.
    public var action: WidgetAction
    /// What was written, or the title of what was chosen.
    public var said: String?
    /// The connection's name and account at the time.
    public var service: String
    public var account: String?
    /// The thing afterwards, when the service told.
    public var row: WidgetModel.Row?
    public var event: CalendarEvent?

    public init(
        id: UUID = UUID(), date: Date, action: WidgetAction, said: String? = nil, service: String, account: String? = nil,
        row: WidgetModel.Row? = nil, event: CalendarEvent? = nil
    ) {
        self.id = id
        self.date = date
        self.action = action
        self.said = said
        self.service = service
        self.account = account
        self.row = row
        self.event = event
    }
}

extension WidgetDeed {
    /// Whether an answer of that moment did not have it yet.
    public func isAfter(_ answer: Date?) -> Bool { answer.map { date >= $0 } ?? true }
}

public protocol WidgetDeedsRepository: Sendable {
    /// The oldest first.
    func deeds(in conversationID: UUID) async throws -> [WidgetDeed]
    func save(_ deed: WidgetDeed, in conversationID: UUID) async throws
}

extension WidgetModel {
    public func row(of thing: String) -> Row? {
        if let about, about.thing == thing { return about }
        return switch content {
        case .list(let rows), .thread(let rows): rows.first { $0.thing == thing }
        case .table, .fields, .document, .events, .media, .app: nil
        }
    }

    public func event(of thing: String) -> CalendarEvent? {
        if case .events(let events) = content { events.first { $0.id == thing } } else { nil }
    }

    /// The same with what was done since.
    /// - Parameter date: when the service answered. It already knew what was done before, but does not tell all of it.
    public func after(_ deeds: [WidgetDeed], since date: Date? = nil) -> WidgetModel {
        let deeds = deeds.filter { $0.action.connectionID == connectionID }
        var widget = self
        // The newest first: what is known by then stays.
        for deed in deeds.reversed() where !deed.isAfter(date) { widget.show(deed, isOld: true) }
        for deed in deeds where deed.isAfter(date) { widget.show(deed, isOld: false) }
        return widget
    }

    private mutating func show(_ deed: WidgetDeed, isOld: Bool) {
        about?.show(deed, isOld: isOld)
        switch content {
        case .list(let rows): content = .list(rows.map { $0.showing(deed, isOld: isOld) })
        case .thread(let rows): content = .thread(rows.map { $0.showing(deed, isOld: isOld) })
        case .events where isOld: break
        case .events(let events): content = .events(events.map { $0.showing(deed) })
        case .table, .fields, .document, .media, .app: break
        }
    }
}

extension WidgetModel.Row {
    fileprivate func showing(_ deed: WidgetDeed, isOld: Bool) -> Self {
        var row = self
        row.show(deed, isOld: isOld)
        return row
    }

    fileprivate mutating func show(_ deed: WidgetDeed, isOld: Bool) {
        guard let thing, thing == deed.action.thing else { return }
        // Where a mail is now is not among what is known of it, so what was done to it leaves its actions.
        switch deed.action.kind {
        case .archive: actions?.removeAll { $0.kind == .archive }
        case .trash: actions?.removeAll { [.archive, .trash].contains($0.kind) }
        default: break
        }
        guard case .issue(var issue)? = detail else { return }
        if isOld {
            // GitHub does not say with a pull request whether it was approved.
            guard issue.review == nil else { return }
            switch deed.action.kind {
            case .approve: issue.review = .approved
            case .requestChanges: issue.review = .changesRequested
            default: return
            }
            detail = .issue(issue)
            return
        }
        if case .issue(let now)? = deed.row?.detail {
            (issue.state, issue.stateName, issue.colorHex, issue.assignees) = (now.state, now.stateName, now.colorHex, now.assignees)
            issue.checks = now.checks ?? issue.checks
            issue.review = now.review ?? issue.review
        }
        switch deed.action.kind {
        case .approve: issue.review = .approved
        case .requestChanges: issue.review = .changesRequested
        case .merge: issue.settle(.merged)
        case .close: if issue.isOpen { issue.settle(issue.isPullRequest ? .cancelled : .done) }
        case .reopen: if !issue.isOpen { issue.settle(issue.isPullRequest || issue.key?.hasPrefix("#") == true ? .open : .todo) }
        case .rerun: issue.checks = .running
        case .setStatus:
            if deed.row == nil, let name = deed.said { issue.settle(.init(naming: name) ?? issue.state, name: name) }
        case .assignToMe:
            let me = L("Você", "You")
            if deed.row == nil, !issue.assignees.contains(me) { issue.assignees.append(me) }
        case .comment, .reply, .archive, .trash, .accept, .decline, .maybe: break
        }
        detail = .issue(issue)
    }
}

extension WidgetModel.Issue {
    /// Whether there is still something to do about it.
    public var isOpen: Bool { ![.done, .cancelled, .merged].contains(state) }

    fileprivate mutating func settle(_ state: State, name: String? = nil) { (self.state, stateName, colorHex) = (state, name, nil) }
}

extension CalendarEvent {
    fileprivate func showing(_ deed: WidgetDeed) -> Self {
        guard id == deed.action.thing else { return self }
        var event = self
        let answer: EventReply? = switch deed.action.kind {
        case .accept: .accepted
        case .decline: .declined
        case .maybe: .tentative
        default: reply
        }
        event.reply = deed.event?.reply ?? answer
        return event
    }

    /// Its actions, but for the answer that was already given.
    public var openActions: [WidgetAction] {
        (actions ?? []).filter { action in
            switch action.kind {
            case .accept: reply != .accepted
            case .decline: reply != .declined
            case .maybe: reply != .tentative
            default: true
            }
        }
    }
}

extension WidgetModel.Row {
    /// Those of its actions that its state leaves open, the likeliest first.
    public var openActions: [WidgetAction] {
        guard let actions else { return [] }
        guard case .issue(let issue)? = detail else { return actions }
        let open = actions.filter { action in
            switch action.kind {
            case .approve: issue.isOpen && issue.review != .approved
            case .requestChanges: issue.isOpen && issue.review != .changesRequested
            case .merge: issue.isOpen && issue.state != .draft
            case .close: issue.isOpen
            case .reopen: !issue.isOpen && issue.state != .merged
            // GitHub's server does not say how the checks went with the pull request. Opening it asks which one failed.
            case .rerun: issue.isOpen && (issue.checks == .failed || issue.checks == nil)
            case .assignToMe: issue.isOpen && !issue.assignees.contains(L("Você", "You"))
            case .comment, .setStatus, .reply, .archive, .trash, .accept, .decline, .maybe: true
            }
        }
        guard issue.checks == .failed else { return open.filter { $0.kind != .rerun } + open.filter { $0.kind == .rerun } }
        // What failed keeps the rest from happening.
        return open.filter { $0.kind == .rerun } + open.filter { $0.kind != .rerun }
    }
}
