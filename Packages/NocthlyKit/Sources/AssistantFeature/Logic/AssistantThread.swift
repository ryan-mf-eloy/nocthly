import Foundation
import NocthlyCore
import NocthlyDesign
import Observation

/// One conversation: what is shown, what is being written, and the turn that runs. It lives longer than the screen,
/// so an answer keeps coming with the panel closed.
@Observable
final class AssistantThread: Identifiable {
    enum Phase: Equatable { case loading, ready, missing, failed }

    /// Which project the conversation belongs to, and so what its answers can see.
    private enum Reach: Equatable {
        /// Nothing was asked yet: it goes into the project in use.
        case inUse
        /// Chosen before the first question. Using another project counts as changing one's mind.
        case chosen(UUID?, whileUsing: UUID?)
        case own(UUID?)
    }

    struct Dependencies {
        var assistant: any AssistantService
        var conversations: any ConversationsRepository
        var connections: any ConnectionManaging
        var projects: any ProjectsRepository
        var desk: ProjectDesk
        /// Rebuilds the widgets of a stored conversation.
        var widget: AssistantSession.WidgetBuilder?
        /// Without it the widgets only show.
        var actions: (any WidgetActing)?
        var live: LiveTools
        var now: () -> Date
        /// How long the runtime may take to save what was written before a stop.
        var settling: Duration
    }

    let id: UUID
    private(set) var phase: Phase
    private(set) var title = ""
    private var reach: Reach
    private(set) var turns: [Turn] = [] { didSet { if isEmpty != turns.isEmpty { isEmpty = turns.isEmpty } } }
    /// Nothing was asked yet. Stored, so what only needs this is not drawn again with every word that arrives.
    private(set) var isEmpty = true
    private(set) var isRunning = false
    private(set) var outcome: TurnOutcome?
    /// What it is doing now, for the closed notch. Stored, so it does not change with every word that arrives.
    private(set) var progress = ""
    private(set) var isEditing = false
    var draft = ComposerDraft()
    /// The question was sent while a file was still coming in, and goes by itself when that is over.
    private(set) var isWaitingForFiles = false
    /// What goes on with the actions of its widgets.
    let widgets: WidgetDesk?

    @ObservationIgnored var onStart: (AssistantThread) -> Void = { _ in }
    @ObservationIgnored var onToolStart: () -> Void = {}
    @ObservationIgnored var onEnd: (AssistantThread) -> Void = { _ in }

    @ObservationIgnored private let dependencies: Dependencies
    @ObservationIgnored private(set) var catalog = ToolCatalog()
    /// The repository has it. A new conversation is only saved with its first question.
    @ObservationIgnored private var isStored = false
    @ObservationIgnored private var messages: [ChatMessage] = []
    @ObservationIgnored private var tools: [String: ToolActivity] = [:]
    @ObservationIgnored private var waiting: Set<String> = []
    @ObservationIgnored private var run: (token: UUID, task: Task<Void, Never>)?
    @ObservationIgnored private var stoppedAt: ContinuousClock.Instant?
    /// A question that was asked again and may still be stored with its old answer.
    @ObservationIgnored private var replaced: ChatMessage?
    /// What went with the last question besides what is drawn with it, to ask it again.
    @ObservationIgnored private var lastContext = AssistantContext()
    /// What was in the field before an edit started.
    @ObservationIgnored private var setAside = ComposerDraft()
    /// The file that is being read for the answer.
    @ObservationIgnored private var fileBeingRead: String?

    /// - Parameter isNew: a conversation nobody saved yet.
    init(id: UUID = UUID(), isNew: Bool, dependencies: Dependencies) {
        self.id = id
        self.dependencies = dependencies
        phase = isNew ? .ready : .loading
        reach = isNew ? .inUse : .own(nil)
        widgets = dependencies.actions.map { WidgetDesk($0, conversationID: id) }
        widgets?.allows = { [weak self] in self?.allows($0) ?? false }
    }

    // MARK: Project

    /// `nil` is everything.
    var projectID: UUID? {
        let used = dependencies.desk.current?.id
        switch reach {
        case .inUse: return used
        case .chosen(let id, let before): return before == used ? id : used
        case .own(let id): return id
        }
    }

    /// Where a conversation that was not asked anything yet will go.
    func choose(_ project: UUID?) {
        if case .own = reach { return }
        reach = .chosen(project, whileUsing: dependencies.desk.current?.id)
    }

    /// Leaves that to the project in use again.
    func followProject() {
        if case .own = reach { return }
        reach = .inUse
    }

    /// Its answers see the other project from the next question on.
    func move(to project: UUID?) async throws {
        guard case .own(let before) = reach else { return choose(project) }
        reach = .own(project)
        guard isStored || isRunning else { return }
        do { try await dependencies.projects.assign(.conversation(id), to: project) } catch {
            reach = .own(before)
            throw error
        }
    }

    // MARK: Stored conversation

    /// Reads the conversation the first time it is shown.
    func load() async {
        guard phase != .ready else { return await refresh() }
        phase = .loading
        do {
            let stored = try await dependencies.conversations.messages(in: id)
            let conversation = try await dependencies.conversations.conversation(id: id)
            await refreshCatalog()
            let past = await activities(in: stored)
            await widgets?.load()
            // Another view may have read it in the meantime.
            guard phase == .loading, !Task.isCancelled else { return }
            guard let conversation else {
                phase = .missing
                return
            }
            isStored = true
            title = conversation.title
            reach = .own(conversation.projectID)
            messages = stored
            tools = past
            turns = Turn.turns(stored, tools: past)
            outcome = Self.outcome(of: turns.last, last: stored.last, in: conversation)
            phase = .ready
        } catch {
            if !Task.isCancelled { phase = .failed }
        }
    }

    /// How a stored answer ended. The conversation is newer than its last message only when the answer came to its end:
    /// stopped by the person, by an error or by the app closing, it looks complete but is not.
    private static func outcome(of turn: Turn?, last message: ChatMessage?, in conversation: Conversation) -> TurnOutcome? {
        guard let turn, let message else { return nil }
        if turn.answer.isEmpty { return .unanswered }
        return conversation.updatedAt > message.createdAt ? nil : .stopped
    }

    /// Takes the title, which is written after the first answer and can be changed in the list, and the project. When the
    /// conversation was erased, such as in the privacy settings, nothing of it stays.
    func refresh() async {
        guard phase == .ready else { return }
        let found: Conversation?
        // What is shown stays when the repository cannot answer.
        do { found = try await dependencies.conversations.conversation(id: id) } catch { return }
        if let found {
            isStored = true
            if title != found.title { title = found.title }
            if reach != .own(found.projectID) { reach = .own(found.projectID) }
        } else if isStored {
            clear()
        }
    }

    private func clear() {
        stop()
        endEditing()
        isStored = false
        phase = .missing
        title = ""
        messages = []
        tools = [:]
        turns = []
        widgets?.clear()
        outcome = nil
        replaced = nil
        lastContext = AssistantContext()
    }

    private func refreshCatalog() async {
        catalog = ToolCatalog(states: await dependencies.connections.currentStates(), entries: dependencies.connections.catalog())
    }

    /// The connections have other tools now. A result can only be drawn with the tool it came from, and what can be done with
    /// it depends on the others.
    func redrawWidgets() async {
        guard phase == .ready, !tools.isEmpty, let build = dependencies.widget else { return }
        await refreshCatalog()
        for (id, tool) in tools {
            guard !tool.isActive, let result = tool.result else { continue }
            let call = ToolCall(id: id, name: tool.name, arguments: tool.arguments)
            // One that is gone takes nothing from the screen.
            guard let widget = await build(call, catalog.tool(named: tool.name), result), tools[id]?.result == result,
                  var drawn = catalog.activity(for: call)
            else { continue }
            drawn.finish(with: result, widget: widget, at: tool.finishedAt)
            tools[id] = drawn
        }
        for turn in Turn.turns(messages, tools: tools).dropLast() {
            if let index = turns.firstIndex(where: { $0.id == turn.id }), turns[index] != turn { turns[index] = turn }
        }
        redrawLastTurn()
    }

    private func activities(in messages: [ChatMessage]) async -> [String: ToolActivity] {
        var found: [String: ToolActivity] = [:]
        // The results of a step are saved together at its end. What the person did on a widget by then came after the call.
        var dates: [String: Date] = [:]
        for (message, call) in messages.flatMap({ message in message.toolCalls.map { (message, $0) } }) {
            dates[call.id] = message.createdAt
            // Without a result, the app closed before the tool finished.
            var activity = catalog.activity(for: call)
            activity?.state = .cancelled
            found[call.id] = activity
        }
        let results = messages.flatMap { message in
            message.parts.compactMap { part in if case .toolResult(let result) = part { (result, message.createdAt) } else { nil } }
        }
        for (result, date) in results {
            guard let activity = found[result.callID] else { continue }
            let call = ToolCall(id: activity.id, name: activity.name, arguments: activity.arguments)
            let widget = await dependencies.widget?(call, catalog.tool(named: activity.name), result)
            found[result.callID]?.finish(with: result, widget: widget, at: min(dates[result.callID] ?? date, date))
        }
        return found
    }

    // MARK: Asking

    /// Sends what is in the field. After `beginEditing`, it replaces the last question.
    func submit() {
        guard draft.canSend, !isRunning, phase == .ready else { return }
        isWaitingForFiles = draft.isAdding
        guard !isWaitingForFiles else { return }
        let question = draft
        if isEditing {
            endEditing()
            replaceLastQuestion(with: question)
        } else {
            draft = ComposerDraft()
            start(question)
        }
    }

    /// Something happened to a file in the field, or to one in what was there before an edit.
    func update(_ file: UUID, _ change: (inout DraftFile) -> Void) {
        if let index = draft.files.firstIndex(where: { $0.id == file }) {
            change(&draft.files[index])
        } else if let index = setAside.files.firstIndex(where: { $0.id == file }) {
            change(&setAside.files[index])
        }
        guard isWaitingForFiles, !draft.isAdding else { return }
        isWaitingForFiles = false
        // Without one of them it may be another question, and that is for the person to say.
        if !draft.files.contains(where: { $0.problem != nil }) { submit() }
    }

    func removeFile(_ id: UUID) {
        draft.files.removeAll { $0.id == id }
        // The question that waited for it is another one now.
        isWaitingForFiles = false
    }

    /// All it has, asked or still in the field.
    var files: [UUID] { turns.flatMap(\.files).map(\.id) + (draft.files + setAside.files).map(\.id) }

    /// Whether a question that was asked mentions it.
    func mentions(_ file: UUID) -> Bool { turns.contains { $0.files.contains { $0.id == file } } }

    func ask(_ question: String) {
        guard !isRunning, phase == .ready else { return }
        // An edit is of the last question, which is about to be another one.
        endEditing()
        start(ComposerDraft(text: question))
    }

    /// Asks the last question again, in place of its answer.
    func retry() {
        guard !isRunning, let last = turns.last, last.canAskAgain else { return }
        endEditing()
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
        isWaitingForFiles = false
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
        ComposerDraft(
            text: turn.question, images: turn.images, files: turn.files.map { DraftFile(file: $0) }, references: turn.references,
            notes: lastContext.notes, purpose: lastContext.purpose
        )
    }

    private func replaceLastQuestion(with question: ComposerDraft) {
        guard let start = messages.lastIndex(where: { $0.role == .user }) else { return }
        // Stopped before it was forgotten, the older one still is what has to go.
        let old = replaced ?? messages[start]
        replaced = old
        messages.removeSubrange(start...)
        turns.removeLast()
        self.start(question) { [weak self] in
            try await self?.forget(old)
            self?.replaced = nil
        }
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
        let text = question.question
        var context = question.context
        context.projectID = projectID
        reach = .own(projectID)
        lastContext = context
        outcome = nil
        isRunning = true
        messages.append(ChatMessage(
            role: .user, parts: context.images.map(MessagePart.image) + context.files.map(MessagePart.file) + context.references.map(MessagePart.reference)
                + (text.isEmpty ? [] : [.text(text)]),
            createdAt: dependencies.now()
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
        fileBeingRead = nil
        for (id, tool) in tools where tool.isActive { tools[id]?.state = .cancelled }
        redrawLastTurn()
        self.outcome = outcome
        isRunning = false
        onEnd(self)
    }

    // MARK: Updates

    private func apply(_ update: AssistantUpdate) {
        switch update {
        case .reading(let file):
            fileBeingRead = file?.name
        case .message(let message):
            if let index = messages.lastIndex(where: { $0.id == message.id }) { messages[index] = message } else { messages.append(message) }
            for call in message.toolCalls where tools[call.id] == nil { tools[call.id] = catalog.activity(for: call) }
        case .toolStarted(let call, let tool):
            tools[call.id] = catalog.activity(for: call, tool: tool)
            if !messages.contains(where: { $0.toolCalls.contains { $0.id == call.id } }) {
                messages.append(ChatMessage(role: .assistant, parts: [.toolCall(call)], createdAt: dependencies.now()))
            }
        case .toolFinished(let result, let widget):
            tools[result.callID]?.finish(with: result, widget: widget, at: dependencies.now())
        case .usage, .finished:
            return
        }
        redrawLastTurn()
        if case .toolStarted = update { onToolStart() }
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

    // MARK: Actions of the widgets

    /// Whether the connection has the tool now and the project of the conversation has the connection. Asked again when it runs.
    private func allows(_ action: WidgetAction) -> Bool {
        guard dependencies.live.has(action) else { return false }
        guard let projectID else { return true }
        guard let project = dependencies.desk.project(projectID) else { return false }
        return project.connections?.contains(action.connectionID) ?? true
    }

    /// The action of a widget that is waiting for this answer.
    func widgetAction(waitingFor request: ApprovalRequest) -> WidgetActionDraft? {
        guard case .connection(let id, let tool) = request.tool.origin else { return nil }
        return widgets?.draft(sending: request.call.arguments, to: tool, of: id)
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
        if let fileBeingRead { return L("Lendo \(fileBeingRead)", "Reading \(fileBeingRead)") }
        if let tool = turns.last?.tools.last(where: \.isActive) { return ActionText.progress(of: tool) }
        if case .answer = turns.last?.blocks.last?.content { return L("Escrevendo a resposta", "Writing the answer") }
        return L("Pensando", "Thinking")
    }
}

extension Turn {
    nonisolated var canAskAgain: Bool { !question.isEmpty || !images.isEmpty || !files.isEmpty }
}
