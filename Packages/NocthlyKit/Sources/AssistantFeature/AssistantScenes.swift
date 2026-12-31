import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

public enum AssistantScenes {
    public static func all() -> [SnapshotScene] {
        [
            scene("assistant-start", AppServices.demo()),
            scene("assistant-start-nothing-connected", AppServices.demo(isEmpty: true)),
            scene("assistant-start-no-ai", AssistantSamples.withoutAI()),
            scene("assistant-conversation", AppServices.demo(), route: DemoData.conversationID),
            running("assistant-thinking", []),
            running("assistant-writing", AssistantSamples.writing),
            running("assistant-tools", AssistantSamples.toolStates),
            approval("assistant-approval", DemoData.approval),
            approval("assistant-approval-destructive", AssistantSamples.destructiveApproval),
            running("assistant-error-key", [], error: AgentError.missingKey(.anthropicAPI)),
            running("assistant-error-limit", AssistantSamples.writing, error: AgentError.rateLimited(retryAfter: 20)),
            running("assistant-cut", AssistantSamples.writing + [.finished(.maxTokens)]),
            composer("assistant-composer", AssistantSamples.fullDraft),
            editing("assistant-editing"),
            scene("assistant-history", AssistantSamples.withHistory(), isHistoryOpen: true),
            scene("assistant-history-no-match", AssistantSamples.withHistory(), isHistoryOpen: true, query: "xyz"),
            scene("assistant-history-empty", AppServices.demo(isEmpty: true), isHistoryOpen: true),
            scene("assistant-missing", AppServices.demo(), route: UUID()),
        ]
    }

    private static func scene(
        _ name: String, _ services: AppServices, route: UUID? = nil, isHistoryOpen: Bool = false, query: String = "",
        prepare: (AssistantSession) -> Void = { _ in }
    ) -> SnapshotScene {
        let notch = NotchModel()
        notch.send(.open(.assistant(conversation: route)))
        let settings = SettingsStore(fileURL: nil)
        settings.settings.ai.models[.assistant] = ModelRef(backend: .anthropicAPI, model: "smart")
        let session = AssistantSession(
            services: services, notch: notch, settings: settings, widget: { _, _, _ in DemoData.listWidget }, now: { DemoData.now }
        )
        session.start()
        prepare(session)
        let history = HistoryModel(repository: services.conversations, now: { DemoData.now })
        history.query = query
        return SnapshotScene(name, size: NotchLayout.size(for: .assistant(conversation: nil))) {
            AssistantRootView(services: services, notch: notch, session: session, history: history, isHistoryOpen: isHistoryOpen)
                // The strip beside the camera, which the app shell keeps.
                .padding(.top, 32)
                .nocthlyEnvironment()
        }
    }

    private static func running(_ name: String, _ updates: [AssistantUpdate], error: AgentError? = nil) -> SnapshotScene {
        var services = AppServices.demo()
        services.assistant = SampleAssistant(updates: updates, error: error)
        return scene(name, services) { $0.accept(AssistantDraft(text: AssistantSamples.question, sendsNow: true)) }
    }

    private static func approval(_ name: String, _ request: ApprovalRequest) -> SnapshotScene {
        var services = AppServices.demo()
        services.assistant = SampleAssistant(updates: [.toolStarted(request.call, request.tool)])
        let approvals = services.approvals
        return scene(name, services) {
            $0.accept(AssistantDraft(text: AssistantSamples.request, sendsNow: true))
            Task { _ = await approvals.decide(request) }
        }
    }

    private static func composer(_ name: String, _ draft: AssistantDraft) -> SnapshotScene {
        scene(name, AppServices.demo()) { $0.accept(draft) }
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
            ))], createdAt: DemoData.now, model: ModelRef(backend: .anthropicAPI, model: "smart"))),
        ]
    }

    private static var notes: ToolCall {
        ToolCall(id: "notes", name: "notes_search", arguments: ["query": .string(L("lançamento", "launch"))])
    }

    /// One tool in each state, the last one still running.
    static var toolStates: [AssistantUpdate] {
        let search = ToolCall(id: "call_1", name: "notion_search", arguments: ["query": .string(L("lançamento", "launch"))])
        let agenda = ToolCall(id: "agenda", name: "calendar_events", arguments: ["from": "2027-01-15"])
        let message = DemoData.approval.call
        let meetings = ToolCall(id: "meetings", name: "meetings_search", arguments: ["query": .string(L("taxa de erro", "error rate"))])
        return [
            .toolStarted(search, DemoData.notionTool), .toolFinished(DemoData.searchResult, DemoData.listWidget),
            .toolStarted(notes, nil), .toolFinished(.text("1", callID: notes.id), nil),
            .toolStarted(agenda, nil),
            .toolFinished(.text(L("O acesso ao calendário está desligado.", "Calendar access is off."), callID: agenda.id, isError: true), nil),
            .toolStarted(message, DemoData.slackTool),
            .toolFinished(.text("The person did not allow this action.", callID: message.id, isError: true), nil),
            .toolStarted(meetings, nil),
        ]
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

    static func withoutAI() -> AppServices {
        var services = AppServices.demo()
        services.backends = services.backends.map { DemoBackend(id: $0.id, state: .needsKey) }
        return services
    }

    static func withHistory() -> AppServices {
        let services = AppServices.demo()
        let repository = DemoConversations(isEmpty: false)
        let older: [(String, TimeInterval)] = [
            (L("Resumo da reunião de ontem", "Summary of yesterday's meeting"), 7_200),
            (L("Resposta para o cliente da Northwind sobre prazos e valores", "Reply to the Northwind client about dates and prices"), 90_000),
            (L("Ideias para a página de preços", "Ideas for the pricing page"), 100_000),
            (L("Erro de sincronização no iPhone", "Sync error on the iPhone"), 300_000),
            (L("Roteiro do vídeo de demonstração", "Demo video script"), 420_000),
            (L("Planilha de custos de dezembro", "December cost sheet"), 1_900_000),
        ]
        for (title, age) in older {
            let date = DemoData.now.addingTimeInterval(-age)
            repository.save(Conversation(title: title, createdAt: date, updatedAt: date))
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
