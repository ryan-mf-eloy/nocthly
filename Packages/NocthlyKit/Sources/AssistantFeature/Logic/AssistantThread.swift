import Foundation
import NocthlyCore
import Observation

/// One conversation: what is shown, what is being written, and the turn that runs. It lives longer than the screen,
/// so an answer keeps coming with the panel closed.
@Observable
final class AssistantThread: Identifiable {
    enum Phase: Equatable { case loading, ready, missing, failed }

    struct Dependencies {
        var assistant: any AssistantService
        var conversations: any ConversationsRepository
        var connections: any ConnectionManaging
        /// Rebuilds the widgets of a stored conversation.
        var widget: AssistantSession.WidgetBuilder?
        var now: () -> Date
        /// How long the runtime may take to save what was written before a stop.
        var settling: Duration
    }

    let id: UUID
    private(set) var phase: Phase
    private(set) var title = ""
    private(set) var turns: [Turn] = []
    private(set) var isRunning = false
    private(set) var outcome: TurnOutcome?
    /// What it is doing now, for the closed notch. Stored, so it does not change with every word that arrives.
    private(set) var progress = ""
    private(set) var isEditing = false
    var draft = ComposerDraft()

    @ObservationIgnored var onStart: (AssistantThread) -> Void = { _ in }
    @ObservationIgnored var onEnd: (AssistantThread) -> Void = { _ in }

    @ObservationIgnored private let dependencies: Dependencies
    @ObservationIgnored private(set) var catalog = ToolCatalog()
    @ObservationIgnored private var messages: [ChatMessage] = []
    @ObservationIgnored private var tools: [String: ToolActivity] = [:]
    @ObservationIgnored private var waiting: Set<String> = []
    @ObservationIgnored private var run: (token: UUID, task: Task<Void, Never>)?
    @ObservationIgnored private var stoppedAt: ContinuousClock.Instant?
    /// What went with the last question besides its text and pictures, to ask it again.
    @ObservationIgnored private var lastContext = AssistantContext()
    /// What was in the field before an edit started.
    @ObservationIgnored private var setAside = ComposerDraft()

    /// - Parameter isNew: a conversation nobody saved yet.
    init(id: UUID = UUID(), isNew: Bool, dependencies: Dependencies) {
        self.id = id
        self.dependencies = dependencies
        phase = isNew ? .ready : .loading
    }

    // MARK: Stored conversation

    /// Reads the conversation the first time it is shown, and its title every time.
    func load() async {
        guard phase != .ready else { return await refreshTitle() }
        phase = .loading
        do {
            let stored = try await dependencies.conversations.messages(in: id)
            let conversation = try await dependencies.conversations.conversation(id: id)
            await refreshCatalog()
            let past = await activities(in: stored)
            // Another view may have read it in the meantime.
            guard phase == .loading, !Task.isCancelled else { return }
            guard let conversation else {
                phase = .missing
                return
            }
            title = conversation.title
            messages = stored
            tools = past
            turns = Turn.turns(stored, tools: past)
            outcome = turns.last.map { $0.answer.isEmpty ? .unanswered : nil } ?? nil
            phase = .ready
        } catch {
            if !Task.isCancelled { phase = .failed }
        }
    }

    /// Follows the title, which is written after the first answer and can be changed in the list.
    func follow() async {
        await load()
        for await _ in dependencies.conversations.changes() { await refreshTitle() }
    }

    private func refreshTitle() async {
        guard let conversation = try? await dependencies.conversations.conversation(id: id) else { return }
        if title != conversation.title { title = conversation.title }
    }

    private func refreshCatalog() async {
        catalog = ToolCatalog(states: await dependencies.connections.currentStates())
    }

    private func activities(in messages: [ChatMessage]) async -> [String: ToolActivity] {
        var found: [String: ToolActivity] = [:]
        for call in messages.flatMap(\.toolCalls) {
            // Without a result, the app closed before the tool finished.
            var activity = catalog.activity(for: call)
            activity?.state = .cancelled
            found[call.id] = activity
        }
        for case .toolResult(let result) in messages.flatMap(\.parts) {
            guard let activity = found[result.callID] else { continue }
            let call = ToolCall(id: activity.id, name: activity.name, arguments: activity.arguments)
            let widget = await dependencies.widget?(call, catalog.tool(named: activity.name), result)
            found[result.callID]?.finish(with: result, widget: widget)
        }
        return found
    }

    // MARK: Asking

    /// Sends what is in the field. After `beginEditing`, it replaces the last question.
    func submit() {
        guard draft.canSend, !isRunning, phase == .ready else { return }
        let question = draft
        if isEditing {
            endEditing()
            replaceLastQuestion(with: question)
        } else {
            draft = ComposerDraft()
            start(question)
        }
    }

    func ask(_ question: String) {
        guard !isRunning, phase == .ready else { return }
        start(ComposerDraft(text: question))
    }

    /// Asks the last question again, in place of its answer.
    func retry() {
        guard !isRunning, let last = turns.last, last.canAskAgain else { return }
        replaceLastQuestion(with: lastQuestion(last))
    }

    var canEdit: Bool { !isRunning && turns.last?.canAskAgain == true }

    func beginEditing() {
        guard canEdit, !isEditing, let last = turns.last else { return }
        setAside = draft
        draft = lastQuestion(last)
        isEditing = true
    }

    func endEditing() {
        guard isEditing else { return }
        draft = setAside
        setAside = ComposerDraft()
        isEditing = false
    }

    func stop() {
        guard let run else { return }
        run.task.cancel()
        stoppedAt = .now
        end(run.token, .stopped)
    }

    private func lastQuestion(_ turn: Turn) -> ComposerDraft {
        ComposerDraft(text: turn.question, images: turn.images, notes: lastContext.notes, purpose: lastContext.purpose)
    }

    private func replaceLastQuestion(with question: ComposerDraft) {
        guard let start = messages.lastIndex(where: { $0.role == .user }) else { return }
        let old = messages[start]
        messages.removeSubrange(start...)
        turns.removeLast()
        self.start(question) { [weak self] in try await self?.forget(old) }
    }

    /// Drops the stored question and its answer, so the model does not see them again.
    private func forget(_ question: ChatMessage) async throws {
        if let stoppedAt, stoppedAt.duration(to: .now) < dependencies.settling { try await Task.sleep(for: dependencies.settling) }
        // The runtime saves the question under its own id. One that failed before being saved left nothing behind,
        // and the last stored question is then an older one.
        let stored = try await dependencies.conversations.messages(in: id).last { $0.role == .user }
        guard let stored, stored.id == question.id || stored.createdAt > question.createdAt.addingTimeInterval(-1) else { return }
        try await dependencies.conversations.rewind(id, before: stored.id)
    }

    private func start(_ question: ComposerDraft, after preparation: (() async throws -> Void)? = nil) {
        let text = question.question, context = question.context
        lastContext = context
        outcome = nil
        isRunning = true
        messages.append(ChatMessage(
            role: .user, parts: context.images.map(MessagePart.image) + (text.isEmpty ? [] : [.text(text)]), createdAt: dependencies.now()
        ))
        redrawLastTurn()

        let token = UUID()
        let task = Task {
            do {
                try await preparation?()
                await refreshCatalog()
                try Task.checkCancellation()
                var outcome: TurnOutcome?
                for try await update in dependencies.assistant.send(text, in: id, context: context) {
                    guard run?.token == token else { return }
                    if case .finished(let reason) = update { outcome = Self.outcome(of: reason) } else { apply(update) }
                }
                end(token, outcome ?? (turns.last?.answer.isEmpty == true ? .unanswered : nil))
            } catch {
                end(token, error is CancellationError ? .stopped : TurnOutcome(error))
            }
        }
        run = (token, task)
        onStart(self)
    }

    private static func outcome(of reason: StopReason) -> TurnOutcome? {
        switch reason {
        case .cancelled: .stopped
        case .maxTokens: .cut
        // A refusal explains itself in the answer.
        case .endTurn, .toolUse, .refusal: nil
        }
    }

    private func end(_ token: UUID, _ outcome: TurnOutcome?) {
        guard run?.token == token else { return }
        run = nil
        waiting = []
        for (id, tool) in tools where tool.isActive { tools[id]?.state = .cancelled }
        redrawLastTurn()
        self.outcome = outcome
        isRunning = false
        onEnd(self)
    }

    // MARK: Updates

    private func apply(_ update: AssistantUpdate) {
        switch update {
        case .message(let message):
            if let index = messages.lastIndex(where: { $0.id == message.id }) { messages[index] = message } else { messages.append(message) }
            for call in message.toolCalls where tools[call.id] == nil { tools[call.id] = catalog.activity(for: call) }
        case .toolStarted(let call, let tool):
            tools[call.id] = catalog.activity(for: call, tool: tool)
            if !messages.contains(where: { $0.toolCalls.contains { $0.id == call.id } }) {
                messages.append(ChatMessage(role: .assistant, parts: [.toolCall(call)], createdAt: dependencies.now()))
            }
        case .toolFinished(let result, let widget):
            tools[result.callID]?.finish(with: result, widget: widget)
        case .usage, .finished:
            return
        }
        redrawLastTurn()
    }

    /// Only the last turn changes, so the others keep their views.
    private func redrawLastTurn() {
        let start = messages.lastIndex { $0.role == .user } ?? messages.startIndex
        var shown = tools
        for id in waiting where shown[id]?.state == .running { shown[id]?.state = .waiting }
        guard let turn = Turn(messages[start...], tools: shown) else { return }
        if turns.last?.id != turn.id { turns.append(turn) } else if turns.last != turn { turns[turns.count - 1] = turn }
        let progress = currentProgress
        if self.progress != progress { self.progress = progress }
    }

    // MARK: Approvals

    /// Which of the running tools is waiting for this answer. Command-line agents use other ids for their calls.
    func waitingTool(for request: ApprovalRequest) -> String? {
        guard isRunning else { return nil }
        if tools[request.call.id]?.isActive == true { return request.call.id }
        return tools.values.first {
            $0.isActive && $0.name == request.call.name && $0.arguments == request.call.arguments
        }?.id
    }

    func setWaiting(_ ids: Set<String>) {
        guard waiting != ids else { return }
        waiting = ids
        redrawLastTurn()
    }

    private var currentProgress: String {
        if let tool = turns.last?.tools.last(where: \.isActive) { return tool.title }
        if case .answer = turns.last?.blocks.last?.content { return L("Escrevendo a resposta", "Writing the answer") }
        return L("Pensando", "Thinking")
    }
}

extension Turn {
    nonisolated var canAskAgain: Bool { !question.isEmpty || !images.isEmpty }
}
