import Foundation
import NocthlyCore
import Observation

/// Everything the assistant is doing, whether its screen is open or not. The app makes one, starts it and keeps it.
@Observable
public final class AssistantSession {
    /// Draws a tool result natively, the same function `AgentRuntime` takes. Here it brings back the widgets of
    /// stored conversations.
    public typealias WidgetBuilder = @Sendable (ToolCall, ToolDescriptor?, ToolResult) async -> WidgetModel?

    private enum PeekAction {
        static let review = "assistant.review"
        static let deny = "assistant.deny"
    }

    private static let keptThreads = 12

    /// Called with what the person should know while they are not looking at the assistant.
    @ObservationIgnored public var onNotice: (Peek) -> Void

    /// Waiting for an answer, oldest first.
    private(set) var approvals: [ApprovalRequest] = []
    /// Answers that finished out of sight.
    private(set) var unread: Set<UUID> = []
    private(set) var running: [AssistantThread] = []
    /// The conversation that starts with the next question.
    private(set) var fresh: AssistantThread
    let models: ModelChoices
    let attacher: Attacher
    let mentions: MentionModel
    /// The microphone of the composer.
    let dictation: FieldDictation

    @ObservationIgnored let services: AppServices
    @ObservationIgnored let notch: NotchModel
    @ObservationIgnored private let dependencies: AssistantThread.Dependencies
    /// Conversations opened lately, the latest last.
    @ObservationIgnored private var threads: [AssistantThread] = []
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []
    @ObservationIgnored private var isOnScreen = false
    /// The peek that announced each finished answer.
    @ObservationIgnored private var announced: [UUID: UUID] = [:]

    public convenience init(services: AppServices, notch: NotchModel, settings: SettingsStore, widget: WidgetBuilder? = nil) {
        self.init(services: services, notch: notch, settings: settings, widget: widget, now: { Date() }, settling: .milliseconds(250))
    }

    init(
        services: AppServices, notch: NotchModel, settings: SettingsStore, widget: WidgetBuilder? = nil,
        now: @escaping () -> Date, settling: Duration = .zero
    ) {
        self.services = services
        self.notch = notch
        dependencies = AssistantThread.Dependencies(
            assistant: services.assistant, conversations: services.conversations, connections: services.connections,
            projects: services.projects, desk: services.projectDesk, widget: widget, actions: services.widgetActions, live: LiveTools(), now: now,
            settling: settling
        )
        let models = ModelChoices(backends: services.backends, settings: settings)
        self.models = models
        attacher = Attacher(services: services) { models.support }
        mentions = MentionModel(services: services, now: now)
        dictation = FieldDictation(services, settings: settings)
        fresh = AssistantThread(isNew: true, dependencies: dependencies)
        onNotice = { [weak notch] in notch?.send(.show($0)) }
        prepare(fresh)
    }

    deinit { listeners.forEach { $0.cancel() } }

    // MARK: For the app

    /// Starts listening for approvals and for changes to the conversations. Calling it again does nothing.
    public func start() {
        guard listeners.isEmpty else { return }
        listeners = [
            Task { [weak self, requests = services.approvals.pending()] in
                for await requests in requests { self?.receive(requests) }
            },
            Task { [weak self, changes = services.conversations.changes()] in
                for await _ in changes { await self?.refreshThreads() }
            },
            Task { [weak self, live = dependencies.live, states = services.connections.states()] in
                for await states in states where live.take(states) {
                    for thread in self?.threads ?? [] { await thread.redrawWidgets() }
                }
            },
        ]
    }

    /// What to show beside the closed notch.
    public var activity: LiveActivity? {
        running.last.map { .agentWorking(conversation: $0.id, label: $0.progress) }
    }

    /// Something finished or waits for the person: worth a mark on the assistant's tab.
    public var hasNews: Bool { !unread.isEmpty || !approvals.isEmpty }

    /// Call it from `NotchModel.onPeekAction`. Returns false when the peek belongs to someone else.
    @discardableResult
    public func perform(_ action: Peek.Action, of peek: Peek) -> Bool {
        switch action.id {
        case PeekAction.review: notch.send(.open(peek.route ?? .assistant(conversation: nil)))
        case PeekAction.deny: services.approvals.resolve(id: peek.id, with: .deny)
        default: return false
        }
        return true
    }

    var now: Date { dependencies.now() }

    // MARK: Conversations

    /// The conversation of a route. Safe to call while a view is drawn: it changes nothing a view observes.
    func thread(for conversation: UUID?) -> AssistantThread {
        guard let conversation else { return fresh }
        if let index = threads.firstIndex(where: { $0.id == conversation }) {
            let thread = threads.remove(at: index)
            threads.append(thread)
            return thread
        }
        let thread = AssistantThread(id: conversation, isNew: false, dependencies: dependencies)
        prepare(thread)
        keep(thread)
        return thread
    }

    /// Takes what another screen wants to ask. It goes into the project it comes with, or else into the one in use.
    func accept(_ draft: AssistantDraft) {
        let content = ComposerDraft(draft), project = draft.context.projectID
        guard draft.sendsNow, content.canSend else {
            fresh.draft.add(content)
            attacher.add(draft.files, to: fresh)
            if let project { fresh.choose(project) }
            return
        }
        send(content) { if let project { $0.choose(project) } else { $0.followProject() } }
    }

    /// Shows a file of a question in the app the person uses for it.
    func open(_ file: FileAttachment) async throws {
        guard let url = await services.attachments?.url(for: file.id) else { throw FileReadingError.missing }
        services.system.open(url)
    }

    /// Goes to what a question points to.
    func open(_ reference: MessageReference) {
        let id = UUID(uuidString: reference.target)
        switch reference.kind {
        case .note: notch.send(.open(.notes(note: id)))
        case .meeting: notch.send(.open(.meetings(meeting: id)))
        case .project: notch.send(.open(.projects(project: id)))
        case .connection: notch.send(.open(.connections))
        case .skill: notch.send(.open(.settings(.assistant)))
        case .event: if let url = reference.url { services.system.open(url) } else { notch.send(.open(.meetings(meeting: nil))) }
        }
    }

    /// A suggestion of the new conversation, asked in the project that conversation shows.
    func ask(_ suggestion: Suggestion) {
        let project = fresh.projectID
        send(ComposerDraft(text: suggestion.question, notes: suggestion.notes)) { $0.choose(project) }
    }

    private func send(_ content: ComposerDraft, placing: (AssistantThread) -> Void) {
        // What the person was writing stays where it is.
        let thread = fresh.draft.isEmpty ? fresh : makeThread()
        placing(thread)
        thread.draft = content
        thread.submit()
    }

    /// The person goes to a new conversation. A project chosen there before does not outlive an empty field.
    func startNew() {
        if fresh.draft.isEmpty { fresh.followProject() }
        notch.write(in: .assistant(conversation: nil))
    }

    /// The person leaves the last question as it was.
    func cancelEditing(_ thread: AssistantThread) {
        let left = thread.draft.files.map(\.id)
        thread.endEditing()
        attacher.stop(left)
    }

    /// Forgets a conversation that is being deleted.
    func forget(_ conversation: UUID) {
        if let thread = threads.first(where: { $0.id == conversation }) {
            thread.stop()
            attacher.stop(thread.files)
            threads.removeAll { $0 === thread }
        }
        markSeen(conversation)
    }

    func isRunning(_ conversation: UUID) -> Bool { running.contains { $0.id == conversation } }

    private func makeThread() -> AssistantThread {
        let thread = AssistantThread(isNew: true, dependencies: dependencies)
        prepare(thread)
        return thread
    }

    private func prepare(_ thread: AssistantThread) {
        thread.onStart = { [weak self] in self?.didStart($0) }
        thread.onToolStart = { [weak self] in self?.matchApprovals() }
        thread.onEnd = { [weak self] in self?.didEnd($0) }
        thread.widgets?.isWaiting = { [weak self, weak thread] draft in
            self?.approvals.contains { thread?.widgetAction(waitingFor: $0) === draft } == true
        }
    }

    private func keep(_ thread: AssistantThread) {
        threads.append(thread)
        while threads.count > Self.keptThreads,
              let index = threads.firstIndex(where: {
                  !$0.isRunning && $0.draft.isEmpty && $0.widgets?.isBusy != true && !unread.contains($0.id) && $0 !== thread
              }) {
            threads.remove(at: index)
        }
    }

    /// Titles change in the list, and conversations can be erased in the privacy settings.
    private func refreshThreads() async {
        for thread in threads {
            await thread.refresh()
            if thread.phase == .missing { markSeen(thread.id) }
        }
        for thread in [fresh] + threads { await attacher.dropErased(from: thread) }
    }

    private func markSeen(_ conversation: UUID) {
        if unread.contains(conversation) { unread.remove(conversation) }
        if let peek = announced.removeValue(forKey: conversation) { notch.send(.dismissPeek(id: peek)) }
    }

    private func didStart(_ thread: AssistantThread) {
        running.append(thread)
        guard !threads.contains(where: { $0 === thread }) else { return }
        keep(thread)
        if thread === fresh { fresh = makeThread() }
        if notch.state.isExpanded, notch.state.route == .assistant(conversation: nil) {
            notch.send(.open(.assistant(conversation: thread.id)))
        }
    }

    private func didEnd(_ thread: AssistantThread) {
        running.removeAll { $0 === thread }
        matchApprovals()
        if thread.outcome == .stopped { attacher.stop(thread.turns.last?.files.map(\.id) ?? []) }
        guard thread.outcome != .stopped, !isShowing(thread.id) else { return }
        unread.insert(thread.id)
        let peek = Self.peek(for: thread)
        announced[thread.id] = peek.id
        onNotice(peek)
    }

    // MARK: Screen

    /// The assistant's screen is open, on this conversation.
    func show(_ conversation: UUID?) {
        if !isOnScreen { lookAtKnowledge() }
        isOnScreen = true
        approvals.forEach { notch.send(.dismissPeek(id: $0.id)) }
        if let conversation { markSeen(conversation) }
    }

    /// What the person gave to look things up in may have changed on the disk. A question may be next.
    private func lookAtKnowledge() {
        guard let knowledge = services.knowledge else { return }
        Task { await knowledge.refresh() }
    }

    func hide() {
        guard isOnScreen else { return }
        isOnScreen = false
        approvals.forEach { onNotice(peek(for: $0)) }
    }

    private func isShowing(_ conversation: UUID) -> Bool {
        isOnScreen && notch.state.isExpanded && notch.state.route == .assistant(conversation: conversation)
    }

    // MARK: Approvals

    /// The thread an approval belongs to. `nil` when something else asked, such as an app inside a widget.
    func thread(waitingFor request: ApprovalRequest) -> AssistantThread? {
        running.first { $0.waitingTool(for: request) != nil } ?? threads.first { $0.widgetAction(waitingFor: request) != nil }
    }

    /// Those of the conversation on screen come first; otherwise the oldest does.
    func approvals(for conversation: UUID) -> [ApprovalRequest] {
        let own = approvals.filter { thread(waitingFor: $0)?.id == conversation }
        return own + approvals.filter { request in !own.contains { $0.id == request.id } }
    }

    func answer(_ request: ApprovalRequest, _ decision: ApprovalDecision) {
        services.approvals.resolve(id: request.id, with: decision)
    }

    private func receive(_ requests: [ApprovalRequest]) {
        let known = Set(approvals.map(\.id)), current = Set(requests.map(\.id))
        for id in known.subtracting(current) { notch.send(.dismissPeek(id: id)) }
        approvals = requests
        matchApprovals()
        guard !isOnScreen else { return }
        for request in requests where !known.contains(request.id) { onNotice(peek(for: request)) }
    }

    private func matchApprovals() {
        for thread in running { thread.setWaiting(Set(approvals.compactMap { thread.waitingTool(for: $0) })) }
        // An approval can come before its tool. Once they meet, its notice leads to the conversation.
        for request in approvals where thread(waitingFor: request) != nil {
            let peek = peek(for: request)
            if notch.state.peeks.contains(where: { $0.id == peek.id && $0.route != peek.route }) { notch.send(.show(peek)) }
        }
    }

    // MARK: Peeks

    private func peek(for request: ApprovalRequest) -> Peek {
        let thread = thread(waitingFor: request)
        // The name is enough to find the mark of a service that did not come from the catalog.
        let service = (thread ?? fresh).catalog.service(of: request).iconID ?? (request.tool.origin == .native ? nil : request.destination)
        return Peek(
            id: request.id, symbol: "hand.raised", service: service,
            title: thread?.widgetAction(waitingFor: request).flatMap { $0.isConfirmed ? $0.sentence + "?" : nil } ?? ApprovalText.question(for: request),
            message: ToolText.mainValue(of: request.call.arguments) ?? "",
            actions: [
                Peek.Action(id: PeekAction.review, title: L("Ver", "Review"), isPrimary: true),
                Peek.Action(id: PeekAction.deny, title: L("Agora não", "Not now")),
            ],
            route: .assistant(conversation: thread?.id), duration: nil
        )
    }

    private static func peek(for thread: AssistantThread) -> Peek {
        let route = NotchRoute.assistant(conversation: thread.id)
        if case .failed(let message, _) = thread.outcome {
            return Peek(symbol: "exclamationmark.triangle", title: L("A resposta parou", "The answer stopped"), message: message, route: route, duration: 8)
        }
        let title = thread.title.isEmpty ? L("Resposta pronta", "Answer ready") : thread.title
        return Peek(symbol: "text.bubble", title: title, message: PlainText.preview(of: thread.turns.last?.answer ?? ""), route: route, duration: 8)
    }
}

nonisolated enum PlainText {
    /// The first sentence or so of an answer, without its Markdown.
    static func preview(of markdown: String, limit: Int = 140) -> String {
        let line = markdown.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { line in line.contains(where: \.isLetter) && !line.hasPrefix("```") } ?? ""
        var text = String(line.drop { "#>-* ".contains($0) })
        text.replace(#/\[([^\]]*)\]\([^)]*\)/#) { String($0.output.1) }
        text.removeAll { "*`".contains($0) }
        return text.count > limit ? text.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…" : text
    }
}
