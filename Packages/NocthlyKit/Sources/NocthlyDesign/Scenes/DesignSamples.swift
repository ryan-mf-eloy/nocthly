import Foundation
import NocthlyCore

/// Invented content for `DesignScenes`.
enum DesignSamples {
    /// One model of each line, with the levels it really has.
    static let models: [ModelInfo] = {
        func model(_ backend: BackendID, _ id: String, _ efforts: ReasoningEffort...) -> ModelInfo {
            ModelInfo(ref: ModelRef(backend: backend, model: id), name: id, efforts: efforts, defaultEffort: .medium)
        }
        return ["claude-fable-5-2", "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5"].map {
            model(.anthropicAPI, $0, .low, .medium, .high, .xhigh, .max)
        } + ["gpt-6.3-astra", "gpt-6.2-sol"].map {
            model(.openAIAPI, $0, .low, .medium, .high, .xhigh, .max)
        } + ["gpt-6.1-terra", "gpt-6-luna"].map {
            model(.openAIAPI, $0, .off, .low, .medium, .high, .xhigh, .max)
        } + ["gemini-carbon", "gemini-neon", "gemini-helium", "gemini-flash"].map {
            model(.geminiAPI, $0, .low, .medium, .high)
        }
    }()

    /// Friday, 15 January 2027.
    static let now = Date(timeIntervalSince1970: 1_800_020_520)

    static var markdown: String {
        L("""
        # Plano da semana

        Fechar a **versão 1.0** até quinta e *só depois* pensar no resto. Detalhes em [example.com](https://example.com).

        ## Pronto para sair
        - [x] Congelar o escopo
        - [ ] Gravar a demonstração
          - roteiro com a Marina
          - legenda em inglês

        1. Rodar `swift test`
        2. Publicar ~~na sexta~~ na quinta

        > Quem revisa por último aperta o botão.

        | Etapa | Dona | Dias |
        |:--|:--|--:|
        | Textos | Marina | 2 |
        | Vídeo | Theo | 1,5 |
        """, """
        # Plan for the week

        Ship **version 1.0** by Thursday and think about the rest *later*. Details at [example.com](https://example.com).

        ## Ready to go
        - [x] Freeze the scope
        - [ ] Record the demo
          - script with Marina
          - captions in Portuguese

        1. Run `swift test`
        2. Publish ~~on Friday~~ on Thursday

        > Whoever reviews last pushes the button.

        | Step | Owner | Days |
        |:--|:--|--:|
        | Copy | Marina | 2 |
        | Video | Theo | 1.5 |
        """)
    }

    static var code: String {
        L("O limite é lido uma vez, na abertura:", "The limit is read once, at launch:") + """


        ```swift
        /// Reads the limit and falls back to 8.
        func limit(from settings: Settings) -> Int {
            let value = settings["limit"] ?? "8"
            return Int(value) ?? 8 // never nil
        }
        ```

        ---

        ```json
        { "limit": 12, "sync": true, "name": "nocthly" }
        ```

        ![\(L("Diagrama do fluxo", "Flow diagram"))](https://example.com/flow.png)
        """
    }

    static var events: [CalendarEvent] {
        [
            CalendarEvent(
                id: "1", title: L("Feriado municipal", "City holiday"), start: now.addingTimeInterval(-36_000),
                end: now.addingTimeInterval(40_000), isAllDay: true, calendarName: L("Feriados", "Holidays"), colorHex: "#34D399"
            ),
            CalendarEvent(
                id: "2", title: L("Revisão de lançamento", "Launch review"), start: now.addingTimeInterval(-600),
                end: now.addingTimeInterval(2400), calendarName: L("Trabalho", "Work"), colorHex: "#7C7CFF",
                attendees: ["Marina", "Theo", "Priya", "Sam"], joinURL: URL(string: "https://meet.example.com/abc")
            ),
            CalendarEvent(
                id: "3", title: L("Alinhamento de design", "Design sync"), start: now.addingTimeInterval(86_400),
                end: now.addingTimeInterval(88_200), calendarName: L("Trabalho", "Work"), colorHex: "#FF7A45",
                attendees: ["Theo"], joinURL: URL(string: "https://meet.example.com/def")
            ),
        ]
    }

    static func widget(
        _ title: String, _ serviceName: String, _ serviceID: String?, _ content: WidgetModel.Content
    ) -> WidgetModel {
        WidgetModel(
            title: title, serviceName: serviceName, serviceID: serviceID, content: content, openURL: URL(string: "https://example.com")
        )
    }

    static var list: WidgetModel {
        let link = URL(string: "https://example.com/item")
        let titles = [
            L("Tela de permissões", "Permissions screen"), L("Ajustar animação de abertura", "Tune the opening animation"),
            L("Atalho não responde após suspensão", "Shortcut stops after sleep"), L("Traduzir ajustes", "Translate settings"),
            L("Medir consumo parado", "Measure idle usage"), L("Exportar notas", "Export notes"), L("Revisar textos", "Review copy"),
        ]
        let colors = ["#FBBF24", "#7C7CFF", "#FF6B6B", "#34D399", "#7C7CFF", "#FBBF24", "#34D399"]
        return widget(L("Minhas tarefas", "My issues"), "Linear", "linear", .list(titles.enumerated().map { index, title in
            WidgetModel.Row(
                id: "\(index)", title: title, subtitle: index % 2 == 0 ? L("Em andamento", "In progress") : L("A fazer", "To do"),
                trailing: "NOC-\(41 + index)", colorHex: colors[index], url: index == 3 ? nil : link
            )
        }))
    }

    static var table: WidgetModel {
        widget(L("Uso por mês", "Usage by month"), "Notion", "notion", .table(
            columns: [L("Mês", "Month"), L("Pessoas", "People"), L("Crescimento", "Growth"), L("Observação", "Remark")],
            rows: [
                [L("Outubro", "October"), "1,204", "+12%", L("Primeiro mês completo", "First full month")],
                [L("Novembro", "November"), "1,518", "+26%", ""],
                [L("Dezembro", "December"), "1,493", "-2%", L("Férias", "Holidays")],
            ]
        ))
    }

    static var fields: WidgetModel {
        widget("NOC-41", "Linear", "linear", .fields([
            .init(label: L("Estado", "Status"), value: L("Em andamento", "In progress")),
            .init(label: L("Responsável", "Assignee"), value: "Marina Alves"),
            .init(label: L("Prazo", "Due"), value: L("22 de janeiro", "January 22")),
            .init(label: L("Endereço", "Address"), value: "https://example.com/noc-41"),
        ]))
    }

    static var thread: WidgetModel {
        widget("#\(L("lancamento", "launch"))", "Slack", "slack", .thread([
            .init(
                id: "1", title: "Theo Brandt", subtitle: L("O vídeo ficou pronto: https://example.com/video", "The video is ready: https://example.com/video"),
                trailing: "10:12", url: URL(string: "https://example.com/1")
            ),
            .init(id: "2", title: "Priya Nair", subtitle: L("Lindo! Só trocaria a última frase.", "Lovely! I would only change the last line."), trailing: "10:15"),
            .init(id: "3", title: "Marina", subtitle: L("Troco agora.", "Changing it now."), trailing: "10:16"),
        ]))
    }

    static var media: WidgetModel {
        let picture = URL(fileURLWithPath: "/System/Library/CoreServices/DefaultDesktop.heic")
        let missing = URL(fileURLWithPath: "/nonexistent.png")
        return widget(L("Resultados", "Results"), "Higgsfield", "higgsfield", .media([
            .init(kind: .image, url: picture, caption: L("Abertura", "Opening")),
            .init(kind: .video, url: missing, caption: L("Animação, 5 s", "Animation, 5 s")),
            .init(kind: .audio, url: missing.appending(path: "a"), caption: L("Trilha", "Track")),
            .init(kind: .image, url: missing.appending(path: "b"), caption: L("Imagem indisponível", "Image unavailable")),
        ]))
    }

    static var app: WidgetModel {
        widget(L("Mapa de rotas", "Route map"), "Maps", nil, .app(
            connectionID: UUID(uuidString: "00000000-0000-4000-8000-000000000001") ?? UUID(), resourceURI: "ui://maps/route",
            input: .null, result: .text("", callID: "1")
        ))
    }
}
