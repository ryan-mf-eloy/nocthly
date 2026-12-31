import Foundation
import NocthlyCore

/// Sample content for previews, snapshots and demo mode. All names are invented.
public enum DemoData {
    /// Fixed so that snapshots are reproducible: Friday, 15 January 2027, 10:42 in São Paulo.
    public static let now = Date(timeIntervalSince1970: 1_800_020_520)

    static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", number))!
    }

    public static let meetingID = id(1)
    public static let conversationID = id(2)
    public static let noteID = id(3)
    public static let notionID = id(10)
    public static let linearID = id(11)
    public static let slackID = id(12)

    public static var events: [CalendarEvent] {
        [
            CalendarEvent(
                id: "e1", title: L("Revisão de lançamento", "Launch review"), start: now.addingTimeInterval(-2520),
                end: now.addingTimeInterval(1080), calendarName: L("Trabalho", "Work"), colorHex: "#7C7CFF",
                attendees: ["Marina Alves", "Theo Brandt", "Priya Nair"], joinURL: URL(string: "https://meet.example.com/abc")
            ),
            CalendarEvent(
                id: "e2", title: L("Almoço com Sam", "Lunch with Sam"), start: now.addingTimeInterval(6480),
                end: now.addingTimeInterval(10980), calendarName: L("Pessoal", "Personal"), colorHex: "#FF7A45"
            ),
            CalendarEvent(
                id: "e3", title: L("Alinhamento de design", "Design sync"), start: now.addingTimeInterval(15480),
                end: now.addingTimeInterval(18180), calendarName: L("Trabalho", "Work"), colorHex: "#7C7CFF",
                attendees: ["Theo Brandt"], joinURL: URL(string: "https://zoom.example.com/j/1")
            ),
        ]
    }

    /// Of nobody: one account of the Mac, one that was signed in to here, and what is only on this Mac.
    public static var calendars: [CalendarAccount] {
        [
            CalendarAccount(id: "mac.google", route: .mac, serviceID: "google-calendar", name: "luiza@example.com", calendars: [
                .init(id: "g1", name: L("Trabalho", "Work"), colorHex: "#7C7CFF"),
                .init(id: "g2", name: L("Time de produto", "Product team"), colorHex: "#33B679"),
                .init(id: "g3", name: L("Feriados no Brasil", "Holidays in Brazil"), colorHex: "#F6BF26"),
            ]),
            CalendarAccount(id: id(500).uuidString, route: .outlook, serviceID: "outlook", name: "luiza@northwind.example", calendars: [
                .init(id: "\(id(500).uuidString)/1", name: L("Calendário", "Calendar"), colorHex: "#28A8EA"),
                .init(id: "\(id(500).uuidString)/2", name: L("Plantão", "On call"), colorHex: "#E67C73"),
            ]),
            CalendarAccount(id: "mac.local", route: .mac, name: L("Neste Mac", "On this Mac"), calendars: [
                .init(id: "l1", name: L("Pessoal", "Personal"), colorHex: "#FF7A45"),
                .init(id: "l2", name: L("Aniversários", "Birthdays"), colorHex: "#A79BFF"),
            ]),
        ]
    }

    public static var notes: [Note] {
        func note(_ number: Int, _ body: String, pinned: Bool = false, age: TimeInterval, in project: UUID? = nil) -> Note {
            Note(
                id: id(number), body: body, isPinned: pinned,
                createdAt: now.addingTimeInterval(-age - 86_400), updatedAt: now.addingTimeInterval(-age), projectID: project
            )
        }
        return [
            note(3, L(
                """
                # Checklist de lançamento

                Tudo que precisa estar pronto antes de **quinta-feira**.

                ## Produto
                - [x] Congelar o escopo da versão 1.0
                - [x] Revisar textos com a Marina
                - [ ] Gravar o vídeo de demonstração
                - [ ] Publicar as notas da versão

                ## Técnica
                > Lembrar de validar em um Mac sem notch.

                ```swift
                let panel = NotchPanel(frame: frame, hiddenFromCapture: true)
                panel.orderFrontRegardless()
                ```

                Detalhes no [plano](https://example.com/plano) e em [[Metas da semana]].
                """,
                """
                # Launch checklist

                Everything that must be ready before **Thursday**.

                ## Product
                - [x] Freeze the 1.0 scope
                - [x] Review the copy with Marina
                - [ ] Record the demo video
                - [ ] Publish the release notes

                ## Engineering
                > Remember to validate on a Mac without a notch.

                ```swift
                let panel = NotchPanel(frame: frame, hiddenFromCapture: true)
                panel.orderFrontRegardless()
                ```

                Details in the [plan](https://example.com/plan) and in [[Weekly goals]].
                """
            ), pinned: true, age: 40, in: launchProjectID),
            note(4, L("# Referência rápida\nAtalhos e endereços que sempre esqueço.", "# Quick reference\nShortcuts and addresses I always forget."), pinned: true, age: 3600),
            note(5, L("# Metas da semana\n- [ ] Fechar contrato\n- [ ] Revisar métricas", "# Weekly goals\n- [ ] Close the contract\n- [ ] Review metrics"), age: 18_000, in: clientProjectID),
            note(6, "const res = await fetch(url, {\n  method: 'POST',\n})", age: 50_000),
            note(7, L("# Notas da reunião, 14 jan\nDecidimos adiar o beta em uma semana.", "# Meeting notes, Jan 14\nWe decided to push the beta by one week."), age: 90_000, in: launchProjectID),
            note(8, L("# Tokens de design\nRaio 30, 16 e 10.", "# Design tokens\nRadius 30, 16 and 10."), age: 180_000, in: clientProjectID),
        ]
    }

    public static var meeting: Meeting {
        Meeting(
            id: meetingID, title: L("Revisão de lançamento", "Launch review"), appName: "Zoom",
            startedAt: now.addingTimeInterval(-1458), attendees: ["Marina Alves", "Theo Brandt", "Priya Nair"],
            event: events.first { $0.id == "e1" }.map(LinkedEvent.init), language: L("pt-BR", "en-US"), projectID: launchProjectID
        )
    }

    public static var pastMeeting: Meeting {
        Meeting(
            id: id(20), title: L("Planejamento do trimestre", "Quarter planning"), appName: "Google Meet",
            startedAt: now.addingTimeInterval(-90_000), endedAt: now.addingTimeInterval(-86_900),
            attendees: ["Marina Alves", "Priya Nair"],
            event: LinkedEvent(
                id: "p1", title: L("Planejamento do trimestre", "Quarter planning"), start: now.addingTimeInterval(-90_000),
                end: now.addingTimeInterval(-86_400), calendarName: L("Trabalho", "Work"), colorHex: "#7C7CFF"
            ),
            summary: L(
                """
                ## Resumo
                O time definiu três prioridades para o trimestre e adiou o beta em uma semana para fechar os testes.

                ## Decisões
                - Beta em 22 de janeiro
                - Integração com o Notion entra na primeira versão

                ## Próximos passos
                - **Marina:** revisar a página de preços até terça
                - **Você:** enviar o plano de testes hoje
                """,
                """
                ## Summary
                The team set three priorities for the quarter and pushed the beta by one week to finish testing.

                ## Decisions
                - Beta on January 22
                - The Notion integration ships in the first version

                ## Next steps
                - **Marina:** review the pricing page by Tuesday
                - **You:** send the test plan today
                """
            ), projectID: launchProjectID
        )
    }

    public static var segments: [TranscriptSegment] {
        func segment(_ number: Int, _ source: AudioSource, _ speaker: String?, _ text: String, _ start: Double) -> TranscriptSegment {
            TranscriptSegment(id: id(number), source: source, speaker: speaker, text: text, start: start, end: start + 6)
        }
        return [
            segment(100, .others, "Marina", L("Vamos passar pelo que falta para quinta. O vídeo ainda não foi gravado, certo?", "Let's go through what's left for Thursday. The video hasn't been recorded yet, right?"), 1392),
            segment(101, .me, nil, L("Gravo hoje à tarde. O roteiro já está pronto.", "I'll record it this afternoon. The script is ready."), 1401),
            segment(102, .others, "Theo", L("Perfeito. Então o único risco é a taxa de erro do beta.", "Perfect. Then the only risk is the beta error rate."), 1410),
            segment(103, .others, "Marina", L("Alex, você sabe quanto ficou a taxa de erro na última semana?", "Alex, do you know what the error rate was last week?"), 1438),
        ]
    }

    public static var insights: [MeetingInsight] {
        [
            MeetingInsight(
                id: id(200), kind: .mention, text: L("Quanto ficou a taxa de erro na última semana?", "What was the error rate last week?"),
                detail: L("Ficou em 0,8%, abaixo da meta de 1%. A queda veio da correção de sincronização publicada na terça.", "It was 0.8%, below the 1% target. The drop came from the sync fix released on Tuesday."),
                time: 1438, sources: ["Notion: " + L("Métricas do beta", "Beta metrics"), "Linear: NOC-142"]
            ),
            MeetingInsight(id: id(201), kind: .actionItem, text: L("Gravar o vídeo de demonstração", "Record the demo video"), owner: L("Você", "You"), time: 1401),
            MeetingInsight(id: id(202), kind: .decision, text: L("Lançamento mantido para quinta-feira", "Launch stays on Thursday"), time: 1240),
            MeetingInsight(id: id(203), kind: .question, text: L("Quem responde ao suporte no primeiro fim de semana?", "Who covers support on the first weekend?"), time: 1105),
        ]
    }

    public static var record: MeetingRecord { MeetingRecord(meeting: meeting, segments: segments, insights: insights) }

    public static var live: LiveMeeting {
        LiveMeeting(
            record: record, status: .listening,
            volatile: [.others: L("Se estiver abaixo de um por cento a gente", "If it's under one percent then we")],
            levels: [.me: 0.12, .others: 0.62], continued: [.others: id(103)]
        )
    }

    public static var conversation: Conversation {
        Conversation(
            id: conversationID, title: L("Pendências do lançamento", "Launch blockers"), createdAt: now.addingTimeInterval(-600),
            updatedAt: now.addingTimeInterval(-60), projectID: launchProjectID
        )
    }

    public static var notionTool: ToolDescriptor {
        ToolDescriptor(
            name: "notion_search", title: L("Buscar no Notion", "Search Notion"), description: "Search the workspace.",
            inputSchema: ["type": "object", "properties": ["query": ["type": "string"]]], access: .read,
            origin: .connection(id: notionID, toolName: "notion-search")
        )
    }

    public static var slackTool: ToolDescriptor {
        ToolDescriptor(
            name: "slack_send_message", title: L("Enviar mensagem", "Send message"), description: "Send a message.",
            inputSchema: ["type": "object"], access: .write, origin: .connection(id: slackID, toolName: "send_message")
        )
    }

    public static var searchResult: ToolResult {
        ToolResult(
            callID: "call_1", content: [.text("3 results")],
            structured: ["results": [
                ["id": "p1", "title": .string(L("Métricas do beta", "Beta metrics")), "url": "https://notion.example.com/p1", "last_edited": "2h"],
                ["id": "p2", "title": .string(L("Plano de lançamento", "Launch plan")), "url": "https://notion.example.com/p2", "last_edited": "1d"],
            ]]
        )
    }

    public static var messages: [ChatMessage] {
        [
            ChatMessage(id: id(300), role: .user, parts: [.text(L("O que ainda falta para o lançamento de quinta?", "What's still missing for Thursday's launch?"))], createdAt: now.addingTimeInterval(-120)),
            ChatMessage(id: id(301), role: .assistant, parts: [
                .toolCall(ToolCall(id: "call_1", name: "notion_search", arguments: ["query": "launch"])),
            ], createdAt: now.addingTimeInterval(-110), model: DemoModels.standard),
            ChatMessage(id: id(302), role: .tool, parts: [.toolResult(searchResult)], createdAt: now.addingTimeInterval(-105)),
            ChatMessage(id: id(303), role: .assistant, parts: [.text(L(
                """
                Faltam **dois itens** antes de quinta:

                1. Gravar o vídeo de demonstração. O roteiro está pronto desde ontem.
                2. Publicar as notas da versão, que dependem do vídeo.

                O resto do plano está concluído. Quer que eu reserve um horário hoje à tarde para a gravação?
                """,
                """
                **Two items** are left before Thursday:

                1. Record the demo video. The script has been ready since yesterday.
                2. Publish the release notes, which depend on the video.

                Everything else in the plan is done. Should I block time this afternoon for the recording?
                """
            ))], createdAt: now.addingTimeInterval(-100), model: DemoModels.standard),
        ]
    }

    public static var listWidget: WidgetModel {
        WidgetModel(
            title: L("Buscar: lançamento", "Search: launch"), serviceName: "Notion", serviceID: "notion",
            content: .list([
                .init(id: "p1", title: L("Métricas do beta", "Beta metrics"), trailing: "2 h", symbol: "doc.text", url: URL(string: "https://notion.example.com/p1"), detail: .page(.init(emoji: "📈", place: L("Produto", "Product")))),
                .init(id: "p2", title: L("Plano de lançamento", "Launch plan"), trailing: "1 d", symbol: "doc.text", url: URL(string: "https://notion.example.com/p2"), detail: .page(.init(emoji: "🚀", place: L("Produto", "Product")))),
            ])
        )
    }

    /// One widget of every native kind.
    public static var widgets: [WidgetModel] {
        [
            listWidget,
            WidgetModel(title: "NOC-142", serviceName: "Linear", serviceID: "linear", content: .fields([
                .init(label: L("Estado", "Status"), value: L("Em revisão", "In review")), .init(label: L("Responsável", "Assignee"), value: "Theo Brandt"),
                .init(label: L("Prioridade", "Priority"), value: L("Alta", "High")),
            ])),
            WidgetModel(title: L("#lancamento", "#launch"), serviceName: "Slack", serviceID: "slack", content: .thread([
                .init(id: "1", title: "Marina Alves", subtitle: L("Consegue confirmar o horário da gravação?", "Can you confirm the recording time?"), trailing: "10:31"),
                .init(id: "2", title: "Theo Brandt", subtitle: L("Sala livre das 14h às 16h.", "The room is free from 2 to 4 pm."), trailing: "10:33", detail: .message(.init(channel: L("#lancamento", "#launch"), reactions: [.init("👍", 2)]))),
            ]), place: L("#lancamento", "#launch")),
            WidgetModel(title: L("Hoje", "Today"), serviceName: "Google Calendar", serviceID: "google-calendar", content: .events(events)),
            WidgetModel(title: L("Taxa de erro", "Error rate"), serviceName: "Notion", serviceID: "notion", content: .table(
                columns: [L("Semana", "Week"), L("Erros", "Errors"), L("Meta", "Target")],
                rows: [["1", "1,9%", "1%"], ["2", "1,2%", "1%"], ["3", "0,8%", "1%"]]
            ), place: L("Métricas do beta", "Beta metrics"), figure: .init(
                style: .line, label: L("Taxa de erro", "Error rate"), value: 0.8, change: -0.4, isGood: true, suffix: "%",
                points: [.init("1", 1.9), .init("2", 1.2), .init("3", 0.8)]
            )),
            WidgetModel(title: L("Plano de lançamento", "Launch plan"), serviceName: "Notion", serviceID: "notion", content: .document(markdown: L("## Marcos\n- Beta em 22/01\n- Lançamento na **quinta**", "## Milestones\n- Beta on Jan 22\n- Launch on **Thursday**"))),
        ]
    }

    public static var approval: ApprovalRequest {
        ApprovalRequest(
            id: id(400), tool: slackTool,
            call: ToolCall(id: "call_2", name: "slack_send_message", arguments: [
                "channel": .string(L("#lancamento", "#launch")), "text": .string(L("Gravo o vídeo hoje às 14h.", "I'll record the video today at 2 pm.")),
            ]),
            destination: "Slack"
        )
    }

    public static var connections: [ConnectionState] {
        func tools(_ count: Int, _ base: ToolDescriptor) -> [ToolDescriptor] {
            (0..<count).map { index in
                var tool = base
                if index > 0 { tool.name += "_\(index)" }
                return tool
            }
        }
        return [
            ConnectionState(
                config: ConnectionConfig(id: notionID, name: "Notion", catalogID: "notion", transport: .http(url: URL(string: "https://mcp.notion.com/mcp")!), auth: .oauth),
                status: .connected(toolCount: 14), tools: tools(14, notionTool)
            ),
            ConnectionState(
                config: ConnectionConfig(id: linearID, name: "Linear", catalogID: "linear", transport: .http(url: URL(string: "https://mcp.linear.app/mcp")!), auth: .oauth),
                status: .authorizing
            ),
            ConnectionState(
                config: ConnectionConfig(
                    id: slackID, name: "Slack", catalogID: "slack", transport: .http(url: URL(string: "https://mcp.slack.com/mcp")!),
                    auth: .oauthClient(clientID: "0000.0000", scopes: [])
                ),
                status: .failed(message: L("O login expirou.", "The sign-in expired."))
            ),
        ]
    }
}
