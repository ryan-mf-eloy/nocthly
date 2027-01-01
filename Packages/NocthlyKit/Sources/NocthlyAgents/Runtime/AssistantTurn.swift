import Foundation
import NocthlyCore

/// One turn of a conversation, from the person's message to the final answer.
final class AssistantTurn {
    static let stepLimit = 24
    /// Includes the model's reasoning. The heaviest levels get more.
    private static let outputLimit = 32_000
    /// Longer notes, such as a running transcript, are only sent with their own turn.
    private static let longestKeptNote = 2_000

    private let dependencies: AgentRuntime.Dependencies
    private let conversationID: UUID
    private let emit: (AssistantUpdate) -> Void

    private var messages: [ChatMessage] = []
    private var questionID = UUID()
    private var notes = ""
    /// Now or in a question of before.
    private var hasNotes = false
    /// Read once: what is done on the widgets while this turn runs goes with the next question.
    private var deeds: [WidgetDeed] = []
    private var usage = TokenUsage()
    private var draft: AnswerDraft
    private var hasAnswered = false
    /// Set by command-line backends, saved together with the answer it belongs to.
    private var sessionID: String?
    private var projectID: UUID?
    /// What the conversation is called while it has no real title.
    private var provisionalTitle: String?
    /// Results reported by a backend that runs its own loop, until the message with their calls is saved.
    private var reported: [ToolResult] = []
    /// What the bridge's calls say they belong to, for such a backend.
    private var servedTurn: UUID?
    private var stillAllows: ToolHub.Check = { _ in true }
    private var files = FileDelivery()
    /// Something of the answer came for the last request, whatever it was.
    private var wasHeard = false

    init(_ dependencies: AgentRuntime.Dependencies, conversationID: UUID, emit: @escaping (AssistantUpdate) -> Void) {
        self.dependencies = dependencies
        self.conversationID = conversationID
        self.emit = emit
        draft = AnswerDraft(model: nil, date: dependencies.now())
    }

    func run(_ text: String, context: AssistantContext) async throws {
        try await open(text, context: context)
        let conversation = try await dependencies.conversations.conversation(id: conversationID)
        projectID = conversation?.projectID
        let choice = try await dependencies.router.choose(
            for: context.purpose, override: conversation?.model, needsImages: !context.images.isEmpty || context.files.contains { $0.kind == .image }
        )
        let project = try await Self.project(of: conversation, context: context, dependencies)
        var scope = ToolScope(conversationID: conversationID, isReadOnly: context.purpose == .meetingAnswer, project: project.map(ToolProject.init))
        scope.hasOnlyTheirWords = hasOnlyTheirWords
        // A model must not think it has tools it cannot reach.
        let reachesTools = choice.backend.id != .appleOnDevice
            && (!choice.backend.runsToolLoop || dependencies.bridge?.isReady() ?? true)
        // Fixed for the whole turn: changing the tools between steps would invalidate the provider's cache.
        let tools = reachesTools ? await dependencies.tools.tools(in: scope) : []
        let settings = dependencies.settings(), isBrief = context.purpose == .meetingAnswer || choice.backend.id == .appleOnDevice
        let personal = await PersonalContext(
            dependencies.personal, usesMemory: settings.assistant.memory != .off, projectID: project?.id, conversationID: conversationID, isBrief: isBrief
        )
        let system = SystemPrompt.text(settings: settings, purpose: context.purpose, hasTools: !tools.isEmpty, project: project, personal: personal)
        // A backend's session only holds the messages it saw, so it is useless after another one answered.
        let lastBackend = messages.last { $0.role == .assistant }?.model?.backend
        let session = lastBackend == choice.backend.id ? conversation?.backendSessionID : nil

        let start = scope.project
        stillAllows = { [dependencies, conversationID] tool in
            await Self.allows(tool, since: start, in: conversationID, context: context, dependencies)
        }
        servedTurn = choice.backend.runsToolLoop ? dependencies.tools.beginServing(scope, while: stillAllows) : nil
        defer {
            if let servedTurn {
                dependencies.tools.endServing(servedTurn)
                dependencies.bridge?.revokeTokens(turn: servedTurn)
            }
        }

        if !context.references.isEmpty {
            let text = await ReferenceDelivery(tools: dependencies.tools, projects: dependencies.projects, skills: dependencies.personal.skills)
                .text(for: context.references, in: scope)
            dependencies.pastReferences.withLock { [questionID] all in
                if all.count >= 100 { all.removeAll() }
                all[questionID] = text
            }
        }
        try await deliverFiles(to: choice.backend.id)
        for step in 1...Self.stepLimit {
            func request() -> AgentRequest {
                var request = AgentRequest(
                    model: choice.model.model, system: system, messages: outgoing(isLastStep: step == Self.stepLimit),
                    tools: tools, maxOutputTokens: Self.outputLimit, effort: choice.effort, sessionID: session,
                    // The conversation of a meeting's answer is thrown away as soon as it is written.
                    keepsSession: context.purpose != .meetingAnswer
                )
                request.originals = files.originals
                return request
            }
            let reason: StopReason
            do {
                reason = try await answer(request(), from: choice)
            } catch AgentError.invalidResponse where !wasHeard && !files.originals.isEmpty {
                // A file the service does not like must not end the conversation: from now on it goes as text.
                let refused = Set(files.originals.keys)
                dependencies.refusedFiles.withLock { $0[choice.backend.id, default: []].formUnion(refused) }
                try await deliverFiles(to: choice.backend.id)
                reason = try await answer(request(), from: choice)
            }
            let calls = messages.last?.role == .assistant ? messages.last?.toolCalls ?? [] : []
            guard reason == .toolUse, !choice.backend.runsToolLoop, !calls.isEmpty else {
                try await finish(reason, choice: choice)
                return
            }
            if step < Self.stepLimit {
                scope.hasOnlyTheirWords = hasOnlyTheirWords
                try await runTools(calls, scope: scope)
            } else {
                try await stopAtLimit(calls, model: choice.model)
            }
        }
        try await finish(.endTurn, choice: choice)
    }

    // MARK: Start and end

    /// Saves the person's message.
    private func open(_ text: String, context: AssistantContext) async throws {
        let repository = dependencies.conversations, id = conversationID, date = dependencies.now()
        let existing = try await repository.conversation(id: id)
        messages = try await repository.messages(in: id)
        deeds = await dependencies.deeds(id)
        let title = provisionalTitle(text.isEmpty ? context.files.first?.name ?? "" : text, now: existing?.title ?? "")
        provisionalTitle = title
        dependencies.provisionalTitles.withLock { [conversationID] in $0[conversationID] = title }
        notes = context.notes.filter { !$0.isEmpty }.map { UntrustedText.wrap($0, source: "context") }.joined(separator: "\n\n")
        let hasNotes = existing?.hasNotes == true || !notes.isEmpty
        self.hasNotes = hasNotes
        if existing == nil {
            let conversation = Conversation(id: id, title: title ?? "", createdAt: date, updatedAt: date, projectID: context.projectID, hasNotes: hasNotes)
            try await durably { try await repository.save(conversation) }
        } else {
            try await dependencies.updates.update(id) {
                $0.updatedAt = date
                $0.hasNotes = hasNotes
                if let title { $0.title = title }
            }
        }

        let images = context.images.map(ImageFitting.fit).map(MessagePart.image)
        let question = ChatMessage(
            role: .user, parts: images + context.files.map(MessagePart.file) + context.references.map(MessagePart.reference) + (text.isEmpty ? [] : [.text(text)]), createdAt: date
        )
        questionID = question.id
        if !notes.isEmpty, notes.count <= Self.longestKeptNote {
            dependencies.pastNotes.withLock { [notes] all in
                if all.count >= 200 { all.removeAll() }
                all[question.id] = notes
            }
        }
        try await durably { try await repository.save(question, in: id) }
        messages.append(question)
    }

    /// `nil` once it has a real title. The first question may have had no answer, for instance without an AI to ask.
    private func provisionalTitle(_ text: String, now title: String) -> String? {
        let first = messages.first { $0.role == .user }.map { ConversationTitle.provisional(from: $0.text.isEmpty ? $0.files.first?.name ?? "" : $0.text) }
        guard title.isEmpty || title == first || title == dependencies.provisionalTitles.withLock({ [conversationID] in $0[conversationID] }) else { return nil }
        // Later words say less about what the conversation is about.
        return title.isEmpty ? ConversationTitle.provisional(from: text) : first ?? ConversationTitle.provisional(from: text)
    }

    /// The project whose limits apply. A meeting's answer follows the meeting, since its own conversation is thrown away.
    /// - Throws: when it cannot be read. Going on without it would reach everything.
    private static func project(of conversation: Conversation?, context: AssistantContext, _ dependencies: AgentRuntime.Dependencies) async throws -> Project? {
        guard let id = context.purpose == .meetingAnswer ? context.projectID : conversation?.projectID else { return nil }
        // Deleted since: nothing is in it any more.
        return try await dependencies.projects.project(id: id) ?? Project(id: id, name: "", symbol: "", colorHex: "", connections: [])
    }

    /// Whether a turn that began in `start` may still run `tool`. Meanwhile the person can move the conversation, or take
    /// a service from the project, and what a step reads after that stays in the conversation.
    private static func allows(
        _ tool: ToolDescriptor, since start: ToolProject?, in conversationID: UUID, context: AssistantContext, _ dependencies: AgentRuntime.Dependencies
    ) async -> Bool {
        do {
            let conversation = try await dependencies.conversations.conversation(id: conversationID)
            let now = try await project(of: conversation, context: context, dependencies).map(ToolProject.init)
            return now?.id == start?.id && now?.allows(tool) ?? true
        } catch {
            return false
        }
    }

    private func finish(_ reason: StopReason, choice: ModelRouter.Choice) async throws {
        let date = dependencies.now()
        // Saving a message takes the conversation to the date it was begun. Only an answer that ended goes past it, which
        // is how its screen tells later, when it is read again, that one was interrupted.
        if reason != .cancelled { try await dependencies.updates.update(conversationID) { $0.updatedAt = date } }
        if let provisionalTitle, reason != .cancelled, reason != .refusal,
           let asked = messages.first(where: { $0.id == questionID }),
           let answer = messages.last(where: { $0.role == .assistant })?.text, !asked.text.isEmpty || !asked.files.isEmpty {
            let question = (asked.files.map(\.mention) + [asked.text]).joined(separator: " ")
            // Runs on its own: the person already has the answer, and closing the panel must not lose the title.
            Task { [dependencies, conversationID] in
                await ConversationTitle.write(
                    question: question, answer: answer, conversationID: conversationID, replacing: provisionalTitle, after: choice,
                    using: dependencies
                )
            }
        }
        emit(.finished(reason == .toolUse ? .endTurn : reason))
    }

    private func stopAtLimit(_ calls: [ToolCall], model: ModelRef) async throws {
        try await save(ChatMessage(role: .tool, parts: calls.map {
            .toolResult(.text("Not run: the limit of \(Self.stepLimit) steps was reached.", callID: $0.id, isError: true))
        }, createdAt: dependencies.now()))
        let notice = L(
            "Parei depois de \(Self.stepLimit) passos. Se quiser, peça para eu continuar.",
            "I stopped after \(Self.stepLimit) steps. Ask me to continue if you like."
        )
        let message = ChatMessage(role: .assistant, parts: [.text(notice)], createdAt: dependencies.now(), model: model)
        try await save(message)
        emit(.message(message))
    }

    // MARK: What the model sees

    /// The same for all steps of the turn.
    private func deliverFiles(to backend: BackendID) async throws {
        guard let reader = dependencies.files, let repository = dependencies.attachments else { return }
        files = try await FileDelivery(ConversationHistory.prepared(messages), FileDelivery.Context(
            backend: backend, questionID: questionID, refused: dependencies.refusedFiles.withLock { $0[backend] ?? [] },
            reader: reader, repository: repository, onReading: { [emit] in emit(.reading($0)) }
        ))
    }

    /// The history with everything that is not the person's own words marked. Never changes what was already sent
    /// in this turn, only adds to it.
    private func outgoing(isLastStep: Bool) -> [ChatMessage] {
        var names: [String: String] = [:]
        for call in messages.flatMap(\.toolCalls) { names[call.id] = call.name }
        var outgoing = ConversationHistory.prepared(messages).map { message in
            switch message.role {
            case .user: described(message)
            case .assistant: message
            case .tool: marked(message, names: names)
            }
        }
        if isLastStep, let last = outgoing.indices.last, case .toolResult(var result)? = outgoing[last].parts.last {
            result.content.append(.text("[This is the last step. Answer now with what you have: more tool calls will not run.]"))
            outgoing[last].parts[outgoing[last].parts.count - 1] = .toolResult(result)
        }
        return outgoing
    }

    private func described(_ message: ChatMessage) -> ChatMessage {
        let kept = message.id == questionID ? notes : dependencies.pastNotes.withLock { $0[message.id] } ?? ""
        let before = messages.last { $0.role == .user && $0.createdAt < message.createdAt }?.createdAt ?? .distantPast
        let done = WidgetDeed.note(deeds.filter { $0.date > before && $0.date <= message.createdAt })
        let pieces = message.files.map { files.pieces[$0.id] ?? FileDelivery.Piece(text: $0.mention) }
        let pointed = message.references.isEmpty ? ""
            : dependencies.pastReferences.withLock { $0[message.id] } ?? message.references.map(ReferenceDelivery.mention).joined(separator: "\n")
        let sections = [SystemPrompt.timestamp(message.createdAt), done, kept, pointed] + pieces.map(\.text) + [message.text]
        // Whole files first, then pictures, then words: the order the services ask for.
        let originals = message.files.filter { files.pieces[$0.id]?.isOriginal == true }.map(MessagePart.file)
        let images = message.parts.filter { if case .image = $0 { true } else { false } } + pieces.flatMap(\.images).map(MessagePart.image)
        var message = message
        message.parts = originals + images + [.text(sections.filter { !$0.isEmpty }.joined(separator: "\n\n"))]
        return message
    }

    private func marked(_ message: ChatMessage, names: [String: String]) -> ChatMessage {
        var message = message
        message.parts = message.parts.map { part in
            guard case .toolResult(let result) = part, !SkillTool.isTrusted(result, of: names[result.callID]) else { return part }
            return .toolResult(UntrustedText.wrap(result, source: names[result.callID] ?? "tool"))
        }
        return message
    }

    /// Whether nothing of what the model has seen came from a tool, a picture, a file or a note of the app. What it wrote after seeing
    /// something of the kind may repeat it, so one of them is enough for the rest of the conversation.
    private var hasOnlyTheirWords: Bool {
        guard !hasNotes else { return false }
        var names: [String: String] = [:]
        for call in messages.flatMap(\.toolCalls) { names[call.id] = call.name }
        return messages.allSatisfy { message in
            message.parts.allSatisfy { part in
                switch part {
                case .text: message.role != .user || message.text.count <= MemoryRules.longestTyped
                case .image, .file, .reference: false
                case .toolResult(let result): names[result.callID].map(MemoryRules.tools.contains) ?? false
                case .reasoning, .toolCall: true
                }
            }
        }
    }

    // MARK: Answer

    private func answer(_ request: AgentRequest, from choice: ModelRouter.Choice) async throws -> StopReason {
        wasHeard = false
        return try await dependencies.retry.run { didShow in
            draft = AnswerDraft(model: choice.model, date: dependencies.now())
            do {
                var stop: StopReason?
                let events = ToolHub.$servedTurn.withValue(servedTurn) { choice.backend.stream(request) }
                for try await event in events {
                    wasHeard = true
                    switch event {
                    case .completed(let reason): stop = reason
                    case .usage(let more):
                        usage.input += more.input
                        usage.output += more.output
                        emit(.usage(usage))
                    case .session(let id): sessionID = id
                    case .toolCallStarted: break
                    case .textDelta, .reasoningDelta, .reasoning, .toolCall, .toolResult:
                        didShow()
                        try await receive(event, runsToolLoop: choice.backend.runsToolLoop)
                    }
                }
                try Task.checkCancellation()
                guard let stop else { throw AgentError.interrupted }
                try await close(stop, runsToolLoop: choice.backend.runsToolLoop)
                return stop
            } catch {
                await keepPartialAnswer()
                throw error
            }
        }
    }

    private func receive(_ event: AgentEvent, runsToolLoop: Bool) async throws {
        if case .toolResult(let result) = event {
            await report(result)
            return
        }
        try await saveReportedStep(model: draft.message.model)
        draft.apply(event)
        emit(.message(draft.message))
        if runsToolLoop, case .toolCall(let call) = event {
            let target = await dependencies.tools.resolve(call)
            emit(.toolStarted(target?.call ?? call, target?.tool))
        }
    }

    /// A result from a backend that runs its own loop. The bridge kept the full version of those it served.
    private func report(_ result: ToolResult) async {
        guard let call = draft.message.toolCalls.first(where: { $0.id == result.callID }) else { return }
        var full = servedTurn.flatMap { dependencies.tools.servedResult(for: call, in: $0) } ?? result
        full.callID = result.callID
        let target = await dependencies.tools.resolve(call)
        let widget = await dependencies.widget(target?.call ?? call, target?.tool, full)
        reported.append(full)
        emit(.toolFinished(full, widget))
    }

    /// Saves the calls and results of a finished step of such a loop, and starts a new message.
    private func saveReportedStep(model: ModelRef?) async throws {
        let calls = draft.message.toolCalls, results = reported
        guard !results.isEmpty, calls.allSatisfy({ call in results.contains { $0.callID == call.id } }) else { return }
        reported = []
        let message = draft.message
        draft = AnswerDraft(model: model, date: dependencies.now())
        try await save(message)
        try await save(ChatMessage(role: .tool, parts: results.map(MessagePart.toolResult), createdAt: dependencies.now()))
    }

    private func close(_ stop: StopReason, runsToolLoop: Bool) async throws {
        try await saveReportedStep(model: draft.message.model)
        reported = []
        // Calls of an answer that ended for another reason may be incomplete, so they never run.
        if stop != .toolUse || runsToolLoop { draft.removeToolCalls() }
        if stop == .refusal, !draft.hasText {
            draft.apply(.textDelta(L("O modelo recusou este pedido. Tente pedir de outro jeito.", "The model declined this request. Try asking in another way.")))
        }
        guard draft.hasText || !draft.message.toolCalls.isEmpty else {
            if hasAnswered || stop == .cancelled { return }
            throw AgentError.invalidResponse(L("O modelo terminou sem escrever nada.", "The model finished without writing anything."))
        }
        let message = draft.message
        try await save(message)
        emit(.message(message))
    }

    private func keepPartialAnswer() async {
        try? await saveReportedStep(model: draft.message.model)
        reported = []
        draft.removeToolCalls()
        draft.removeUnfinishedReasoning()
        guard draft.hasText else { return }
        // The error that stopped the answer is the one to report, not a second one from saving it.
        try? await save(draft.message)
        draft = AnswerDraft(model: nil, date: dependencies.now())
    }

    // MARK: Tools

    /// Neighbouring reads run together. A call that asks or changes something runs alone, in its place.
    private func runTools(_ calls: [ToolCall], scope: ToolScope) async throws {
        var results: [String: ToolResult] = [:]
        var group: [ToolCall] = []
        for call in calls {
            if await dependencies.tools.runsUnattended(call, in: scope) {
                group.append(call)
            } else {
                await run(group, scope: scope, into: &results)
                group = []
                await run([call], scope: scope, into: &results)
            }
        }
        await run(group, scope: scope, into: &results)
        try await save(ChatMessage(role: .tool, parts: calls.compactMap { results[$0.id] }.map(MessagePart.toolResult), createdAt: dependencies.now()))
        try Task.checkCancellation()
    }

    private func run(_ calls: [ToolCall], scope: ToolScope, into results: inout [String: ToolResult]) async {
        guard !calls.isEmpty else { return }
        let tools = dependencies.tools, widget = dependencies.widget, stillAllows = stillAllows
        await withTaskGroup(of: (ToolResult, WidgetModel?).self) { group in
            for call in calls {
                let target = await tools.resolve(call)
                emit(.toolStarted(target?.call ?? call, target?.tool))
                group.addTask {
                    let result = await tools.run(call, in: scope, while: stillAllows)
                    return (result, await widget(target?.call ?? call, target?.tool, result))
                }
            }
            for await (result, widget) in group {
                results[result.callID] = result
                emit(.toolFinished(result, widget))
            }
        }
    }

    // MARK: Saving

    private func save(_ message: ChatMessage) async throws {
        let repository = dependencies.conversations, id = conversationID
        try await durably { try await repository.save(message, in: id) }
        messages.append(message)
        guard message.role == .assistant else { return }
        hasAnswered = true
        if let session = sessionID {
            sessionID = nil
            // One that went to another project meanwhile starts over there: its session knows the old one.
            try await dependencies.updates.update(id) { [projectID] in if $0.projectID == projectID { $0.backendSessionID = session } }
        }
    }

    /// Databases refuse work from a cancelled task, and cancelling is exactly when the partial answer must be kept.
    private func durably(_ work: @escaping @Sendable () async throws -> Void) async throws {
        try await Task { try await work() }.value
    }
}

/// An assistant message being written.
struct AnswerDraft {
    private(set) var message: ChatMessage
    /// The last part is reasoning still being streamed.
    private var isReasoning = false

    init(model: ModelRef?, date: Date) {
        message = ChatMessage(role: .assistant, parts: [], createdAt: date, model: model)
    }

    var hasText: Bool { message.text.contains { !$0.isWhitespace } }

    mutating func apply(_ event: AgentEvent) {
        let wasReasoning = isReasoning
        isReasoning = false
        switch (event, message.parts.last) {
        case (.textDelta(let delta), .text(let text)?):
            message.parts[message.parts.count - 1] = .text(text + delta)
        case (.textDelta(let delta), _):
            message.parts.append(.text(delta))
        case (.reasoningDelta(let delta), .reasoning(let text, _)?) where wasReasoning:
            message.parts[message.parts.count - 1] = .reasoning(text: text + delta, signature: nil)
            isReasoning = true
        case (.reasoningDelta(let delta), _):
            message.parts.append(.reasoning(text: delta, signature: nil))
            isReasoning = true
        case (.reasoning(let text, let signature), _):
            if wasReasoning { message.parts.removeLast() }
            if !text.isEmpty || signature != nil { message.parts.append(.reasoning(text: text, signature: signature)) }
        case (.toolCall(let call), _):
            message.parts.append(.toolCall(call))
        default:
            break
        }
    }

    mutating func removeToolCalls() {
        message.parts.removeAll { if case .toolCall = $0 { true } else { false } }
    }

    mutating func removeUnfinishedReasoning() {
        if isReasoning { message.parts.removeLast() }
        isReasoning = false
    }
}
