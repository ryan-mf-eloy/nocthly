import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

public enum AssistantScenes {
    public static func all() -> [SnapshotScene] {
        [
            scene("assistant-start", AppServices.demo()),
            scene("assistant-start-nothing", AssistantSamples.withNothing()),
            scene("assistant-start-no-ai", AssistantSamples.withoutAI()),
            scene("assistant-conversation", AppServices.demo(), route: DemoData.conversationID),
            running("assistant-thinking", []),
            running("assistant-working", AssistantSamples.working),
            running("assistant-writing", AssistantSamples.writing),
            running("assistant-sources-open", AssistantSamples.toolStates + AssistantSamples.shortAnswer, showsSteps: true),
            approval("assistant-approval", DemoData.approval),
            approval("assistant-approval-keyboard", DemoData.approval, hasKeyboard: true),
            approval("assistant-approval-destructive", AssistantSamples.destructiveApproval),
            // More than fits, with a blank line where it is cut.
            approval("assistant-approval-long", AssistantSamples.longApproval),
            approval("assistant-approval-note", AssistantSamples.noteApproval),
            action("assistant-actions"),
            // The service says that its tool destroys, so the click on the card is not enough.
            action("assistant-actions-approval", waits: true),
            approval("assistant-memory-asks", AssistantSamples.memoryApproval),
            approval("assistant-memory-corrects", AssistantSamples.memoryCorrection),
            running("assistant-memory-kept", AssistantSamples.kept),
            running("assistant-error-key", [], error: AgentError.missingKey(.anthropicAPI)),
            running("assistant-error-limit", AssistantSamples.writing, error: AgentError.rateLimited(retryAfter: 20)),
            running("assistant-cut", AssistantSamples.writing + [.finished(.maxTokens)]),
            composer("assistant-composer", AssistantSamples.fullDraft),
            files("assistant-files", AssistantSamples.files),
            files("assistant-files-coming", AssistantSamples.filesComing),
            // The same file for a model that opens it and for one that does not.
            files("assistant-files-text-only", [AssistantSamples.files[0]], for: ModelRef(backend: .claudeCLI, model: "")),
            sentFiles("assistant-files-sent"),
            scene("assistant-files-over", AppServices.demo(), route: DemoData.conversationID, showsDrop: true),
            // Looking for something after an "@", what was chosen, and how it stays in the question.
            mentioning("assistant-mention", "@"),
            mentioning("assistant-mention-search", L("Avise o time no @s", "Tell the team on @s")),
            mentioned("assistant-mention-field"),
            mentioned("assistant-mention-sent", isSent: true),
            editing("assistant-editing"),
            // The field while somebody speaks, and without the microphone.
            dictating("assistant-dictating"),
            dictating("assistant-dictation-permission", allowsMicrophone: false),
            scene("assistant-picker", AppServices.demo(), route: DemoData.conversationID, opensPicker: true),
            scene("assistant-picker-maximum", AppServices.demo(), route: DemoData.conversationID, effort: .max, opensPicker: true),
            scene("assistant-picker-disconnected", AssistantSamples.withoutKey(), route: DemoData.conversationID, opensPicker: true),
            scene("assistant-history", AssistantSamples.withHistory(), isHistoryOpen: true),
            scene("assistant-history-no-match", AssistantSamples.withHistory(), isHistoryOpen: true, query: "xyz"),
            scene("assistant-history-empty", AppServices.demo(isEmpty: true), isHistoryOpen: true),
            scene("assistant-missing", AppServices.demo(), route: UUID()),
            // With projects: a new conversation in the one in use, one that sees everything, and one of another project than
            // the one in use. Then the past ones, together and of one project.
            scene("assistant-project", AppServices.demo(), projects: .one(DemoData.launchProjectID)),
            scene("assistant-project-everything", AppServices.demo(), projects: .everything),
            scene("assistant-project-conversation", AppServices.demo(), route: DemoData.conversationID, projects: .one(DemoData.clientProjectID)),
            scene("assistant-switcher", AssistantSamples.withHistory(), isHistoryOpen: true, projects: .open),
            scene("assistant-history-projects", AssistantSamples.withHistory(), isHistoryOpen: true, projects: .everything),
            scene("assistant-history-project", AssistantSamples.withHistory(), isHistoryOpen: true, projects: .one(DemoData.clientProjectID)),
            scene("assistant-history-project-empty", AppServices.demo(), isHistoryOpen: true, projects: .one(DemoData.clientProjectID)),
        ]
    }

    /// How much of the projects a picture shows.
    private enum Projects: Equatable { case none, everything, one(UUID), open }

    private static func scene(
        _ name: String, _ services: AppServices, route: UUID? = nil, effort: ReasoningEffort? = nil, isHistoryOpen: Bool = false,
        opensPicker: Bool = false, showsDrop: Bool = false, showsSteps: Bool = false, hasKeyboard: Bool = false, query: String = "", projects: Projects = .none, speaks: Bool = false,
        prepare: (AssistantSession) -> Void = { _ in }
    ) -> SnapshotScene {
        let notch = NotchModel()
        notch.send(.open(.assistant(conversation: route)))
        let settings = SettingsStore(fileURL: nil)
        settings.settings.ai.models[.assistant] = DemoModels.standard
        settings.settings.ai.efforts[DemoModels.standard] = effort
        let session = AssistantSession(
            services: services, notch: notch, settings: settings, widget: { _, _, _ in DemoData.listWidget }, now: { DemoData.now }
        )
        session.start()
        prepare(session)
        let desk = services.projectDesk
        if case .one(let id) = projects { desk.use(id) }
        let history = HistoryModel(services: services, now: { DemoData.now })
        history.query = query
        return SnapshotScene(name, size: NotchLayout.size(for: .assistant(conversation: nil))) {
            AssistantRootView(
                services: services, notch: notch, session: session, history: history, isHistoryOpen: isHistoryOpen, opensPicker: opensPicker,
                showsDrop: showsDrop
            )
            .environment(\.showsAssistantSteps, showsSteps)
            .environment(\.nHasKeyboard, hasKeyboard)
            .environment(\.nShowsProjects, projects == .open)
            .nocthlyEnvironment()
            .task { if projects != .none { await desk.reload() } }
            // Not before there is a field: the scenes are made long before they are drawn.
            .onAppear { if speaks { session.dictation.start() } }
        }
    }

    private static func running(
        _ name: String, _ updates: [AssistantUpdate], error: AgentError? = nil, showsSteps: Bool = false
    ) -> SnapshotScene {
        var services = AppServices.demo()
        services.assistant = SampleAssistant(updates: updates, error: error)
        return scene(name, services, showsSteps: showsSteps) { $0.accept(AssistantDraft(text: AssistantSamples.question, sendsNow: true)) }
    }

    private static func approval(_ name: String, _ request: ApprovalRequest, hasKeyboard: Bool = false) -> SnapshotScene {
        var services = AppServices.demo()
        services.assistant = SampleAssistant(updates: [.toolStarted(request.call, request.tool)])
        let approvals = services.approvals
        return scene(name, services, hasKeyboard: hasKeyboard) {
            $0.accept(AssistantDraft(text: AssistantSamples.request, sendsNow: true))
            Task { _ = await approvals.decide(request) }
        }
    }

    private static func action(_ name: String, waits: Bool = false) -> SnapshotScene {
        var services = AppServices.demo()
        services.assistant = SampleAssistant(updates: AssistantSamples.pullRequest)
        services.connections = DemoConnections([AssistantSamples.github])
        services.widgetActions = SampleActing(approvals: services.approvals)
        return scene(name, services) { session in
            let thread = session.fresh, action = AssistantSamples.rerun
            session.accept(AssistantDraft(text: AssistantSamples.pullRequestQuestion, sendsNow: true))
            guard waits else { return }
            let place = WidgetDesk.Place(card: "pull", connectionID: action.connectionID, thing: action.thing)
            thread.widgets?.open(action, at: place, title: "", serviceID: "github")
            thread.widgets?.confirm(place)
        }
    }

    private static func composer(_ name: String, _ draft: AssistantDraft) -> SnapshotScene {
        scene(name, AppServices.demo()) { $0.accept(draft) }
    }

    private static func files(_ name: String, _ files: [DraftFile], for model: ModelRef = DemoModels.standard) -> SnapshotScene {
        scene(name, AppServices.demo(), route: DemoData.conversationID) { session in
            session.models.selection = model
            session.thread(for: DemoData.conversationID).draft.files = files
        }
    }

    /// Asked with files of every kind, one of which is being read.
    private static func sentFiles(_ name: String) -> SnapshotScene {
        var services = AppServices.demo()
        let files = AssistantSamples.files.map(\.file), picture = AssistantSamples.pictureFile
        services.assistant = SampleAssistant(updates: [.reading(files[1])])
        services.attachments = AssistantSamples.attachments(with: picture)
        return scene(name, services) {
            $0.accept(AssistantDraft(
                text: L("O contrato bate com a planilha?", "Does the contract match the sheet?"),
                context: AssistantContext(files: Array(files.prefix(3)) + [picture]), sendsNow: true
            ))
        }
    }

    private static func mentioning(_ name: String, _ text: String) -> SnapshotScene {
        scene(name, AppServices.demo(), route: DemoData.conversationID) { session in
            session.thread(for: DemoData.conversationID).draft.text = text
            session.mentions.field.query = text.split(separator: "@", omittingEmptySubsequences: false).last.map(String.init)
        }
    }

    private static func mentioned(_ name: String, isSent: Bool = false) -> SnapshotScene {
        var services = AppServices.demo()
        services.assistant = SampleAssistant(updates: AssistantSamples.shortAnswer)
        let note = DemoData.notes[0], skill = DemoData.skills[0]
        let references = [
            MessageReference(kind: .note, target: note.id.uuidString, name: note.title, detail: L("hoje", "today")),
            MessageReference(kind: .skill, target: skill.name, name: skill.displayName), MessageReference(kind: .connection, target: "slack", name: "Slack", serviceID: "slack"),
        ]
        let text = L(
            "Use @\(references[1].name) com o que está em @\(references[0].name) e mande pelo @Slack para a Marina.",
            "Use @\(references[1].name) with what is in @\(references[0].name) and send it on @Slack to Marina."
        )
        return scene(name, services) { $0.accept(AssistantDraft(text: text, context: AssistantContext(references: references), sendsNow: isSent)) }
    }

    private static func dictating(_ name: String, allowsMicrophone: Bool = true) -> SnapshotScene {
        var services = AppServices.demo()
        if !allowsMicrophone { services.permissions = SamplePermissions() }
        return scene(name, services, route: DemoData.conversationID, speaks: true)
    }

    private static func editing(_ name: String) -> SnapshotScene {
        scene(name, AppServices.demo(), route: DemoData.conversationID) { session in
            let thread = session.thread(for: DemoData.conversationID)
            Task {
                await thread.load()
                thread.beginEditing()
            }
        }
    }
}

/// Situations the shared demo data does not cover.
private enum AssistantSamples {
    static var question: String { L("O que ainda falta para o lançamento de quinta?", "What's still missing for Thursday's launch?") }
    static var request: String { L("Avise o time que gravo o vídeo hoje às 14h.", "Tell the team I'm recording the video today at 2 pm.") }

    static var writing: [AssistantUpdate] {
        [
            .message(ChatMessage(role: .assistant, parts: [
                .reasoning(text: L("Preciso cruzar o checklist com o plano no Notion.", "I need to compare the checklist with the plan in Notion."), signature: nil),
                .toolCall(notes),
            ], createdAt: DemoData.now)),
            .toolStarted(notes, nil),
            .toolFinished(.text(L("1 nota encontrada", "1 note found"), callID: notes.id), nil),
            .message(ChatMessage(role: .assistant, parts: [.text(L(
                "Faltam **dois itens** antes de quinta:\n\n1. Gravar o vídeo de demonstração. O roteiro está pronto desde ontem.\n2. Publicar as notas da versão, que",
                "**Two items** are left before Thursday:\n\n1. Record the demo video. The script has been ready since yesterday.\n2. Publish the release notes, which"
            ))], createdAt: DemoData.now, model: DemoModels.standard)),
        ]
    }

    private static var notes: ToolCall {
        ToolCall(id: "notes", name: "notes_search", arguments: ["query": .string(L("lançamento", "launch"))])
    }

    /// Has looked in the notes and looks in Notion now.
    static var working: [AssistantUpdate] {
        [
            .toolStarted(notes, nil), .toolFinished(.text("1", callID: notes.id), nil),
            .toolStarted(ToolCall(id: "call_1", name: "notion_search", arguments: ["query": .string(L("lançamento", "launch"))]), DemoData.notionTool),
        ]
    }

    static var shortAnswer: [AssistantUpdate] {
        [
            .message(ChatMessage(role: .assistant, parts: [.text(L(
                "Falta gravar o vídeo. A agenda não abriu, então não sei se há horário livre hoje.",
                "The video is still to be recorded. The calendar did not open, so I can't tell if there is free time today."
            ))], createdAt: DemoData.now, model: DemoModels.standard)),
            .finished(.endTurn),
        ]
    }

    /// How each tool can end.
    static var toolStates: [AssistantUpdate] {
        let search = ToolCall(id: "call_1", name: "notion_search", arguments: ["query": .string(L("lançamento", "launch"))])
        let agenda = ToolCall(id: "agenda", name: "calendar_events", arguments: ["start": "2027-01-15"])
        let message = DemoData.approval.call
        return [
            .toolStarted(search, DemoData.notionTool), .toolFinished(DemoData.searchResult, nil),
            .toolStarted(notes, nil), .toolFinished(.text("1", callID: notes.id), nil),
            .toolStarted(agenda, nil),
            .toolFinished(.text(L("O acesso ao calendário está desligado.", "Calendar access is off."), callID: agenda.id, isError: true), nil),
            .toolStarted(message, DemoData.slackTool),
            .toolFinished(.interrupted(.notAllowed, "The person did not allow this action.", callID: message.id), nil),
        ]
    }

    // MARK: A card with actions

    static var pullRequestQuestion: String { L("Como está o pull request do gráfico?", "How is the chart pull request doing?") }

    private static let githubID = UUID()

    private static func githubTool(_ name: String, _ title: String, _ access: ToolAccess) -> ToolDescriptor {
        ToolDescriptor(
            name: "github_\(name)", title: title, description: "", inputSchema: ["type": "object"], access: access,
            origin: .connection(id: githubID, toolName: name)
        )
    }

    private static var rerunTool: ToolDescriptor { githubTool("actions_run_trigger", L("Rodar o CI", "Run CI"), .destructive) }

    static var github: ConnectionState {
        ConnectionState(
            config: ConnectionConfig(
                id: githubID, name: "GitHub", catalogID: "github", account: "marina-alves",
                transport: .http(url: URL(string: "https://api.githubcopilot.com/mcp/")!), auth: .oauth
            ),
            status: .connected(toolCount: 5),
            tools: [rerunTool] + ["pull_request_review_write", "add_issue_comment", "merge_pull_request", "update_pull_request"].map { githubTool($0, $0, .write) }
        )
    }

    private static func pullAction(_ kind: WidgetAction.Kind, _ tool: String, _ arguments: JSONValue = [:], input: WidgetAction.Input? = nil) -> WidgetAction {
        WidgetAction(kind: kind, connectionID: githubID, tool: tool, arguments: arguments, input: input, thing: "aurora/app#87", name: "aurora/app#87")
    }

    static var rerun: WidgetAction { pullAction(.rerun, "actions_run_trigger", ["method": "rerun_failed_jobs", "owner": "aurora", "repo": "app", "run_id": 98_712]) }

    static var pullRequest: [AssistantUpdate] {
        let call = ToolCall(id: "pull", name: "github_pull_request_read", arguments: ["owner": "aurora", "repo": "app", "pullNumber": 87])
        let text = WidgetAction.Input.text(argument: "body", isRequired: true)
        let row = WidgetModel.Row(
            id: "87", title: L("Gráfico de uso na tela inicial", "Usage chart on the home screen"), url: URL(string: "https://example.com/87"),
            detail: .issue(.init(key: "#87", state: .open, assignees: ["Theo Brandt"], isPullRequest: true, checks: .failed, review: .waiting)),
            thing: "aurora/app#87", actions: [
                pullAction(.approve, "pull_request_review_write", input: .text(argument: "body", isRequired: false)), pullAction(.merge, "merge_pull_request"),
                pullAction(.comment, "add_issue_comment", input: text), pullAction(.requestChanges, "pull_request_review_write", input: text),
                pullAction(.close, "update_pull_request"), rerun,
            ]
        )
        return [
            .toolStarted(call, githubTool("pull_request_read", L("Ler pull request", "Read pull request"), .read)),
            .toolFinished(.text("#87", callID: call.id), WidgetModel(
                title: "#87", serviceName: "GitHub", serviceID: "github", connectionID: githubID, account: "marina-alves", content: .document(markdown: ""),
                openURL: row.url, place: "aurora/app", about: row
            )),
            .message(ChatMessage(role: .assistant, parts: [.text(L(
                "Está pronto para revisão, mas um teste de tela falhou. Parece instável: os outros **41 passaram**.",
                "It is ready for review, but one screen test failed. It looks flaky: the other **41 passed**."
            ))], createdAt: DemoData.now, model: DemoModels.standard)),
            .finished(.endTurn),
        ]
    }

    static var rerunApproval: ApprovalRequest {
        ApprovalRequest(tool: rerunTool, call: ToolCall(id: "rerun", name: rerunTool.name, arguments: rerun.arguments), destination: "GitHub")
    }

    static var destructiveApproval: ApprovalRequest {
        ApprovalRequest(
            tool: ToolDescriptor(
                name: "notion_delete_page", title: L("Apagar página", "Delete page"), description: "", inputSchema: ["type": "object"],
                access: .destructive,
                origin: .connection(id: DemoData.notionID, toolName: "delete-page")
            ),
            call: ToolCall(id: "delete", name: "notion_delete_page", arguments: [
                "title": .string(L("Plano de lançamento (rascunho antigo)", "Launch plan (old draft)")), "url": "https://notion.example.com/p7",
            ]),
            destination: "Notion"
        )
    }

    static var longApproval: ApprovalRequest {
        var request = DemoData.approval
        request.call.arguments = ["channel": .string(L("#lancamento", "#launch")), "text": .string(L(
            """
            Bom dia, time! O que ficou combinado para quinta:

            1. Gravo o vídeo de demonstração hoje às 14h
            2. A Marina revisa as notas da versão amanhã cedo
            3. O Tiago publica a página de preços na quarta à noite

            Quem encontrar um problema no beta avisa aqui até quarta ao meio-dia.

            O convite para o cliente da Northwind sai depois da revisão.
            """,
            """
            Good morning, team! What we agreed for Thursday:

            1. I record the demo video today at 2 pm
            2. Marina reviews the release notes early tomorrow
            3. Tiago publishes the pricing page on Wednesday night

            Whoever finds a problem in the beta says so here by noon on Wednesday.

            The invitation for the Northwind client goes out after the review.
            """
        ))]
        return request
    }

    static var noteApproval: ApprovalRequest {
        ApprovalRequest(
            tool: ToolDescriptor(
                name: "notes_update", title: L("Editar nota", "Edit note"), description: "", inputSchema: ["type": "object"], access: .write
            ),
            call: ToolCall(id: "note", name: "notes_update", arguments: [
                "id": .string(DemoData.noteID.uuidString), "append": .string(L("- [ ] Gravar o vídeo hoje às 14h", "- [ ] Record the video today at 2 pm")),
            ]),
            destination: L("Notas", "Notes")
        )
    }

    private static func memory(_ arguments: JSONValue) -> ApprovalRequest {
        ApprovalRequest(
            tool: ToolDescriptor(name: "memory_save", title: L("Lembrar", "Remember"), description: "", inputSchema: ["type": "object"], access: .write),
            call: ToolCall(id: "memory", name: "memory_save", arguments: arguments), destination: L("Memória", "Memory")
        )
    }

    static var memoryApproval: ApprovalRequest { memory(["text": .string(DemoData.memories[0].text)]) }

    static var memoryCorrection: ApprovalRequest {
        memory([
            "text": .string(L("Prefere reuniões à tarde e deixa as sextas livres", "Prefers meetings in the afternoon and keeps Fridays free")),
            "replaces": .string(DemoData.memories[0].text), "everywhere": true,
        ])
    }

    /// The line that says it, with the way to take it back.
    static var kept: [AssistantUpdate] {
        let call = memoryApproval.call, change = MemoryChange(after: DemoData.memories[0])
        return [
            .toolStarted(call, memoryApproval.tool), .toolFinished(ToolResult(callID: call.id, content: [.text("Kept")], structured: change.structured), nil),
            .message(ChatMessage(role: .assistant, parts: [.text(L(
                "Combinado. Vou sugerir manhãs e deixar as sextas de fora.", "Got it. I will suggest mornings and leave Fridays out."
            ))], createdAt: DemoData.now, model: DemoModels.standard)),
            .finished(.endTurn),
        ]
    }

    static var fullDraft: AssistantDraft {
        AssistantDraft(
            text: L(
                "Compare estas duas telas com o plano de lançamento e com o que a Marina pediu na reunião. O que ainda está diferente e o que dá para resolver hoje?",
                "Compare these two screens with the launch plan and with what Marina asked for in the meeting. What is still different, and what can be fixed today?"
            ),
            context: AssistantContext(
                notes: [L("Reunião: Revisão de lançamento", "Meeting: Launch review")],
                images: [ImageAttachment(data: picture, mimeType: "image/png"), ImageAttachment(data: picture, mimeType: "image/png")]
            )
        )
    }

    static var files: [DraftFile] {
        [
            DraftFile(file: FileAttachment(
                name: L("Contrato Northwind.pdf", "Northwind contract.pdf"), kind: .document, mimeType: "application/pdf", byteCount: 1_240_000, pageCount: 12
            )),
            DraftFile(file: FileAttachment(
                name: L("Orçamento 2027.xlsx", "Budget 2027.xlsx"), kind: .sheet, mimeType: "application/x", byteCount: 88_000, pageCount: 3
            ), length: 9_000),
            DraftFile(file: FileAttachment(
                name: L("Ligação com o cliente.m4a", "Client call.m4a"), kind: .audio, mimeType: "audio/m4a", byteCount: 9_400_000, duration: 1_325
            ), length: 21_000),
            DraftFile(file: FileAttachment(
                name: L("Apresentação.pptx", "Deck.pptx"), kind: .slides, mimeType: "application/x", byteCount: 4_100_000, pageCount: 18
            ), length: 6_000),
        ]
    }

    /// On its way, being read, too long to go whole, and two that did not serve.
    static var filesComing: [DraftFile] {
        func file(_ name: String, _ kind: FileAttachment.Kind, pages: Int? = nil) -> FileAttachment {
            FileAttachment(name: name, kind: kind, mimeType: "application/x", byteCount: 2_000_000, pageCount: pages)
        }
        return [
            DraftFile(file: file(L("Demonstração.mov", "Demo.mov"), .video), state: .adding),
            DraftFile(file: file(L("Proposta.docx", "Proposal.docx"), .document), state: .reading),
            DraftFile(file: file(L("Manual.docx", "Handbook.docx"), .document, pages: 640), length: 900_000),
            DraftFile(file: file(L("Salários.xlsx", "Salaries.xlsx"), .sheet), state: .refused(FileReadingError.locked.localizedDescription)),
        ]
    }

    static let pictureFile = FileAttachment(name: "IMG_0412.png", kind: .image, mimeType: "image/png", byteCount: 1_900_000)

    static func attachments(with file: FileAttachment) -> DemoAttachments {
        let url = FileManager.default.temporaryDirectory.appending(path: "nocthly-demo-\(file.id.uuidString).png")
        try? picture.write(to: url)
        return DemoAttachments([file.id: url])
    }

    /// An AI and nothing else.
    static func withNothing() -> AppServices {
        var services = AppServices.demo(isEmpty: true)
        services.backends = AppServices.demo().backends
        return services
    }

    static func withoutAI() -> AppServices {
        var services = AppServices.demo()
        services.backends = services.backends.map { DemoBackend(id: $0.id, state: .needsKey) }
        return services
    }

    /// The key that was in use is gone, and the subscription answers.
    static func withoutKey() -> AppServices {
        var services = AppServices.demo()
        services.backends = services.backends.map { $0.id == .anthropicAPI ? DemoBackend(id: $0.id, state: .needsKey) : $0 }
        return services
    }

    static func withHistory() -> AppServices {
        let services = AppServices.demo()
        let repository = DemoConversations(isEmpty: false)
        let launch = DemoData.launchProjectID, client = DemoData.clientProjectID
        let older: [(String, TimeInterval, UUID?)] = [
            (L("Resumo da reunião de ontem", "Summary of yesterday's meeting"), 7_200, launch),
            (L("Resposta para o cliente da Northwind sobre prazos e valores", "Reply to the Northwind client about dates and prices"), 90_000, client),
            (L("Ideias para a página de preços", "Ideas for the pricing page"), 100_000, launch),
            (L("Erro de sincronização no iPhone", "Sync error on the iPhone"), 300_000, nil),
            (L("Roteiro do vídeo de demonstração", "Demo video script"), 420_000, launch),
            (L("Planilha de custos de dezembro", "December cost sheet"), 1_900_000, client),
        ]
        for (title, age, project) in older {
            let date = DemoData.now.addingTimeInterval(-age)
            repository.save(Conversation(title: title, createdAt: date, updatedAt: date, projectID: project))
        }
        var changed = services
        changed.conversations = repository
        return changed
    }

    /// A small made-up screenshot.
    private static var picture: Data {
        Data(base64Encoded: """
            iVBORw0KGgoAAAANSUhEUgAAAEAAAAAwCAIAAAAuKetIAAAB3ElEQVR42tXTVU5DURSF4T0wXOpe6i0V3N11PLi7u0tx13nAvskJ4aUnaaDQdbMG8P0n+5Iq\
            pY+nTulXp/ZrUgd42rRBni5tSJc+pE8f5hkyRnjGzFFT5hjPnDXOs2RNWLInrNmTPFvOFM+eM23Pnc7LnXGoZnlO1ZxTPedSz/PcmgWeR7Po0S56tUs8n26Z\
            59evBPSrvHzDGi9oWA8a10PGDV7YtMmLmLYi5q0C83ahZYdXZNktsu4WW/d4JbZ9HkHrS20HBK0vtXMAsr7MfkjQehGAqy/POyJovQjA1Vc4jglaX+k4IWi9\
            EgCtr3KeErReCZDrP5Lgk+irnVGSv32SBMTSV7uiJL+cZAiQ6GtcZyS/+yQJiKUXAVh/7Xd9rfucoPUiAFdf574gaH2dhwOk+ujhR4L2K/p6zyXJ3z6hAT/X\
            N3ivSH45iQv4Fb0SgHj3X/pG7zVB6xt91wStb/LdELReCZDrE/cTx1pc+mb/Lcnf/h8C4tGLAMnl/H1AXPoW/x0h3v2XviXAAcj61sA9QetFAK6+Lf+BoPUi\
            AFffHnwkaH1H8Img9UoAtL4z9EzQeiUAWt8VeiFofVf4haD13eFXgtaLAFx9T+SNoPUiAFffG3knaH1vwfsn7Wqwe4nyqtoAAAAASUVORK5CYII=
            """) ?? Data()
    }
}

private struct SamplePermissions: PermissionsService {
    func status(of kind: PermissionKind) -> PermissionStatus { .notDetermined }
    func request(_ kind: PermissionKind) -> PermissionStatus { .denied }
    func openSettings(for kind: PermissionKind) {}
}

/// Sends the updates it was given and then waits, so a moment of a turn can be drawn.
private struct SampleAssistant: AssistantService {
    let updates: [AssistantUpdate]
    var error: AgentError?

    func send(_ text: String, in conversationID: UUID, context: AssistantContext) -> AsyncThrowingStream<AssistantUpdate, any Error> {
        AsyncThrowingStream { continuation in
            updates.forEach { continuation.yield($0) }
            if let error { continuation.finish(throwing: error) }
            if case .finished = updates.last { continuation.finish() }
        }
    }
}

/// Asks for the approval and leaves it there.
private struct SampleActing: WidgetActing {
    let approvals: any ApprovalRequesting

    func perform(_ action: WidgetAction, input: String?, in conversationID: UUID?) async throws -> WidgetDeed {
        _ = await approvals.decide(AssistantSamples.rerunApproval)
        throw WidgetActionError.notApproved
    }
}
