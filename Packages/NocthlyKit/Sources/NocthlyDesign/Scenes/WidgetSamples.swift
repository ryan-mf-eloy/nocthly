import Foundation
import NocthlyCore

/// Results as services give them, on one invented Friday.
enum WidgetSamples {
    static var now: Date { at(14, 38) }

    /// A time of that Friday, or of a day around it, wherever the pictures are taken.
    static func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: calendar.date(byAdding: .day, value: day, to: DesignSamples.now) ?? DesignSamples.now)
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start) ?? start
    }

    private static func link(_ path: String) -> URL? { URL(string: "https://example.com/\(path)") }

    // MARK: - Agenda

    private static func event(
        _ id: String, _ title: String, _ start: Date, _ minutes: Double, _ color: String, _ people: [String] = [], place: String? = nil,
        call: String? = nil, isAllDay: Bool = false
    ) -> CalendarEvent {
        CalendarEvent(
            id: id, title: title, start: start, end: start.addingTimeInterval(minutes * 60), isAllDay: isAllDay, calendarName: L("Trabalho", "Work"),
            colorHex: color, attendees: people, joinURL: call.flatMap(URL.init(string:)), location: place, url: link(id)
        )
    }

    static var today: [CalendarEvent] {
        [
            event("a", L("Diária", "Stand-up"), at(10), 30, "#34D399", ["Theo Brandt", "Ana Souza"]),
            event("b", L("Almoço com a Júlia", "Lunch with Julia"), at(12, 30), 60, "#FBBF24", place: L("Bistrô da esquina", "The corner bistro")),
            event(
                "c", L("Revisão do lançamento", "Launch review"), at(15, 30), 60, "#A79BFF", ["Theo Brandt", "Ana Souza", "Priya Nair", "Sam Lee"],
                call: "https://meet.google.com/abc-defg-hij"
            ),
            event(
                "d", L("Conversa com a Atlas", "Call with Atlas"), at(17), 45, "#FF8A5B", ["Carla Nunes", "Rui Prado"], place: L("Sala 3", "Room 3"),
                call: "https://zoom.us/j/123"
            ),
        ]
    }

    static var overlapping: [CalendarEvent] {
        [
            event("a", L("Diária", "Stand-up"), at(10), 30, "#34D399"),
            event("b", L("Entrevista", "Interview"), at(13, 30), 90, "#5AA2FF", ["Bia Rocha"]),
            event("c", L("Revisão do lançamento", "Launch review"), at(15), 60, "#A79BFF", ["Theo Brandt", "Ana Souza"], call: "https://meet.google.com/abc"),
            event("d", L("Foto do time", "Team photo"), at(15, 30), 45, "#F472B6"),
            event("e", L("Plantão", "On call"), at(0), 1440, "#FBBF24", isAllDay: true),
        ]
    }

    static var full: [CalendarEvent] {
        let titles = [
            L("Café com a Lia", "Coffee with Lia"), L("Diária", "Stand-up"), L("Entrevista", "Interview"), L("Preços", "Pricing"), L("Almoço", "Lunch"),
            L("Revisão", "Review"), L("Suporte", "Support"), L("Atlas", "Atlas"), L("Vendas", "Sales"), L("Yoga", "Yoga"),
        ]
        let hours = [8, 9, 10, 11, 12, 15, 16, 17, 18, 20]
        let colors = ["#FBBF24", "#34D399", "#5AA2FF", "#A79BFF", "#F472B6"]
        return titles.indices.map { event("\($0)", titles[$0], at(hours[$0]), $0.isMultiple(of: 3) ? 30 : 50, colors[$0 % 5], ["Ana Souza"]) }
    }

    static var week: [CalendarEvent] {
        today + [
            event("e", L("Diária", "Stand-up"), at(10, day: 3), 30, "#34D399"),
            event("f", L("Oficina de preços", "Pricing workshop"), at(14, day: 3), 120, "#5AA2FF", ["Ana Souza"]),
            event("g", L("Viagem para Recife", "Trip to Recife"), at(0, day: 5), 1440, "#F472B6", isAllDay: true),
            event("h", L("Demonstração", "Demo"), at(11, day: 6), 60, "#A79BFF", ["Sam Lee"]),
        ]
    }

    static func agenda(_ events: [CalendarEvent]) -> WidgetModel {
        WidgetModel(
            title: L("Eventos", "Events"), serviceName: "Google Calendar", serviceID: "google-calendar", content: .events(events),
            openURL: link("calendar")
        )
    }

    static var free: WidgetModel {
        var made = agenda([])
        made.freeTimes = [DateInterval(start: at(10), end: at(11, 30)), DateInterval(start: at(14), end: at(15)), DateInterval(start: at(16, 30), end: at(18))]
            .map { DateInterval(start: $0.start.addingTimeInterval(3 * 86_400), duration: $0.duration) }
        return made
    }

    // MARK: - Issues

    private static func issue(_ title: String, _ issue: WidgetModel.Issue) -> WidgetModel.Row {
        .init(id: issue.key ?? title, title: title, url: link(issue.key ?? "issue"), detail: .issue(issue))
    }

    static var issues: WidgetModel {
        let design = WidgetModel.Label("Design", colorHex: "#F472B6"), bug = WidgetModel.Label("Bug", colorHex: "#F87171")
        return WidgetModel(title: L("Tarefas", "Issues"), serviceName: "Linear", serviceID: "linear", content: .list([
            issue(L("O notch some depois da suspensão", "The notch is gone after sleep"), .init(
                key: "NOC-151", state: .started, priority: 1, labels: [bug], assignees: ["Theo Brandt"], due: at(12, day: 1)
            )),
            issue(L("Agenda numa linha do tempo", "Calendar on a line of time"), .init(
                key: "NOC-148", state: .review, priority: 2, labels: [design, .init(L("Movimento", "Motion"), colorHex: "#5AA2FF")], assignees: ["Marina Alves"]
            )),
            issue(L("Traduzir os ajustes para o inglês", "Translate the settings to English"), .init(
                key: "NOC-146", state: .todo, priority: 3, assignees: ["Priya Nair"]
            )),
            issue(L("Exportar notas com imagens", "Export notes with pictures"), .init(key: "NOC-133", state: .backlog, priority: 0)),
            issue(L("Medir o consumo com o painel parado", "Measure usage with the panel idle"), .init(
                key: "NOC-129", state: .done, priority: 3, labels: [bug], assignees: ["Theo Brandt"]
            )),
        ]), openURL: link("issues"), place: L("Lançamento", "Launch"))
    }

    static var pullRequests: WidgetModel {
        WidgetModel(title: "Pull requests", serviceName: "GitHub", serviceID: "github", content: .list([
            issue(L("Desenha a agenda numa linha", "Draw the calendar on a line"), .init(
                key: "#214", state: .open, assignees: ["Marina Alves"], isPullRequest: true, checks: .passed, review: .approved
            )),
            issue(L("Atualiza as fontes", "Update the fonts"), .init(
                key: "#212", state: .open, assignees: ["Theo Brandt"], isPullRequest: true, checks: .failed, review: .changesRequested
            )),
            issue(L("Gestos com dois dedos", "Two-finger gestures"), .init(
                key: "#211", state: .draft, assignees: ["Priya Nair"], isPullRequest: true, checks: .running
            )),
            issue(L("Corrige o relógio da reunião", "Fix the meeting clock"), .init(key: "#208", state: .merged, assignees: ["Theo Brandt"], isPullRequest: true)),
        ]), openURL: link("pulls"), place: "nocthly/app")
    }

    static var issue: WidgetModel {
        let row = issue(L("O notch some depois da suspensão", "The notch is gone after sleep"), .init(
            key: "NOC-151", state: .started, stateName: L("Em andamento", "In progress"), priority: 1, labels: [.init("Bug", colorHex: "#F87171")],
            assignees: ["Theo Brandt"], project: L("Lançamento", "Launch"), due: at(12, day: 1)
        ))
        return WidgetModel(title: "NOC-151", serviceName: "Linear", serviceID: "linear", content: .document(markdown: L(
            "Ao abrir a tampa com um monitor externo ligado, o painel fica na tela que não existe mais.\n\n- Só acontece com a tampa fechada por mais de **10 minutos**\n- Volta ao reabrir o app",
            "After opening the lid with an external display attached, the panel stays on a screen that is gone.\n\n- Only after the lid was closed for more than **10 minutes**\n- Comes back when the app is reopened"
        )), openURL: link("NOC-151"), place: L("Lançamento", "Launch"), about: row)
    }

    // MARK: - Messages and mail

    static var messages: WidgetModel {
        func message(_ author: String, _ text: String, _ time: Date, _ detail: WidgetModel.Message = .init()) -> WidgetModel.Row {
            .init(id: "\(time)", title: author, subtitle: text, url: link("message"), date: time, detail: .message(detail))
        }
        return WidgetModel(title: L("#lancamento", "#launch"), serviceName: "Slack", serviceID: "slack", content: .thread([
            message("Theo Brandt", L("O vídeo ficou pronto: https://example.com/video", "The video is ready: https://example.com/video"), at(10, 12)),
            message("Theo Brandt", L("@Priya consegue revisar até o almoço?", "@Priya can you review it before lunch?"), at(10, 13)),
            message(
                "Priya Nair", L("Lindo! Só trocaria a *última frase*. O resto pode ir.", "Lovely! I would only change the *last line*. The rest can go."), at(10, 31),
                .init(reactions: [.init("🎉", 4), .init("👀", 1)], replies: 3)
            ),
            message("Marina Alves", L("Troco agora e subo em #aprovados.", "Changing it now, it goes to #approved."), at(10, 36), .init(reactions: [.init("🙏", 2)])),
        ]), openURL: link("slack"), place: L("#lancamento", "#launch"))
    }

    private static func mail(_ subject: String, _ time: Date, _ mail: WidgetModel.Mail) -> WidgetModel.Row {
        .init(id: subject, title: subject, url: link("mail"), date: time, detail: .mail(mail))
    }

    static var mail: WidgetModel {
        WidgetModel(title: L("E-mails", "Mail"), serviceName: "Gmail", serviceID: "gmail", content: .list([
            mail(L("Contrato da Atlas, versão final", "Atlas contract, final version"), at(13, 5), .init(
                sender: "Carla Nunes", text: L("Oi, Marina. Segue a versão com os prazos que combinamos ontem.", "Hi Marina, here is the version with the dates we agreed on yesterday."),
                isUnread: true, attachments: ["contrato.pdf"]
            )),
            mail(L("Fotos do time", "Team pictures"), at(11, 40), .init(
                sender: "Sam Lee", text: L("Escolhi as doze melhores. O que acha da terceira?", "I picked the best twelve. What about the third one?"), isUnread: true
            )),
            mail(L("Recibo de dezembro", "Receipt for December"), at(9, 0, day: -1), .init(
                sender: L("Nuvem Sul", "South Cloud"), text: L("Seu recibo está pronto. Nenhuma ação é necessária.", "Your receipt is ready. There is nothing to do.")
            )),
        ]), openURL: link("gmail"), place: L("caixa de entrada", "inbox"))
    }

    static var conversation: WidgetModel {
        WidgetModel(title: L("Contrato da Atlas, versão final", "Atlas contract, final version"), serviceName: "Gmail", serviceID: "gmail", content: .thread([
            mail("Marina Alves", at(17, 20, day: -1), .init(
                sender: "Marina Alves", recipients: ["Carla Nunes"], text: L("Carla, conseguimos fechar com entrega em março?", "Carla, can we close with delivery in March?")
            )),
            mail("Carla Nunes", at(13, 5), .init(sender: "Carla Nunes", recipients: ["Marina Alves", "Rui Prado"], text: L(
                "Oi, Marina.\n\nSegue a versão com os prazos que combinamos ontem. A entrega fica para 12 de março e o suporte vai até dezembro.\n\nSe estiver tudo certo, assine por aqui: https://example.com/assinar\n\nAbraço,\nCarla",
                "Hi Marina,\n\nHere is the version with the dates we agreed on yesterday. Delivery is on March 12 and support goes until December.\n\nIf all is well, you can sign here: https://example.com/sign\n\nBest,\nCarla"
            ), attachments: ["contrato-atlas.pdf", L("cronograma.xlsx", "schedule.xlsx")])),
        ]), openURL: link("gmail"), place: "")
    }

    // MARK: - Documents and meetings

    private static func page(_ title: String, _ when: Date, _ page: WidgetModel.Page) -> WidgetModel.Row {
        .init(id: title, title: title, url: link("page"), date: when, detail: .page(page))
    }

    static var pages: WidgetModel {
        WidgetModel(title: L("Busca: lançamento", "Search: launch"), serviceName: "Notion", serviceID: "notion", content: .list([
            page(L("Plano de lançamento", "Launch plan"), at(9), .init(emoji: "🚀", place: L("Produto › Beta", "Product › Beta"))),
            page(L("Tarefas da semana", "Tasks of the week"), at(9, day: -1), .init(kind: .database, place: L("Produto", "Product"))),
            page(L("Perguntas da imprensa", "Questions from the press"), at(9, day: -4), .init(emoji: "🎤", place: "Marketing")),
            page(L("Retrospectiva de dezembro", "December retrospective"), at(9, day: -20), .init(place: L("Time › Rituais", "Team › Rituals"))),
        ]))
    }

    static var page: WidgetModel {
        WidgetModel(title: L("Plano de lançamento", "Launch plan"), serviceName: "Notion", serviceID: "notion", content: .document(markdown: L(
            """
            A beta abre na **quinta, 21**, para as 200 primeiras pessoas da lista.

            ## Antes de abrir
            - [x] Vídeo de trinta segundos
            - [x] Página com o preço
            - [ ] Texto da imprensa, com a [Priya](https://example.com/priya)

            ## Depois
            Uma semana só de conversas. Nada novo entra até a quinta seguinte, e o que chegar pelo suporte tem prioridade.
            """,
            """
            The beta opens on **Thursday, 21**, for the first 200 people on the list.

            ## Before it opens
            - [x] Thirty second video
            - [x] Page with the price
            - [ ] Text for the press, with [Priya](https://example.com/priya)

            ## Afterwards
            A week of conversations only. Nothing new goes in until the next Thursday, and whatever comes from support goes first.
            """
        )), openURL: link("page"), place: "", about: page(L("Plano de lançamento", "Launch plan"), at(9), .init(emoji: "🚀", place: L("Produto › Beta", "Product › Beta"))))
    }

    static var files: WidgetModel {
        WidgetModel(title: L("Arquivos", "Files"), serviceName: "Google Drive", serviceID: "google-drive", content: .list([
            page(L("Orçamento 2027", "Budget 2027"), at(11), .init(kind: .sheet, place: "Marina Alves")),
            page(L("Roteiro do vídeo", "Video script"), at(9, day: -1), .init(kind: .text, place: "Priya Nair")),
            page("contrato-atlas.pdf", at(9, day: -3), .init(kind: .pdf, place: "Carla Nunes")),
            page(L("Fotos do time", "Team pictures"), at(9, day: -9), .init(kind: .folder, place: "Sam Lee")),
        ]), openURL: link("drive"), place: L("recentes", "recent"))
    }

    private static func meeting(_ title: String, _ when: Date, _ meeting: WidgetModel.Meeting) -> WidgetModel.Row {
        .init(id: title, title: title, url: link("meeting"), date: when, detail: .meeting(meeting))
    }

    static var meetings: WidgetModel {
        WidgetModel(title: L("Reuniões", "Meetings"), serviceName: "Granola", serviceID: "granola", content: .list([
            meeting(L("Preço da beta", "Price of the beta"), at(11), .init(people: ["Theo Brandt", "Ana Souza", "Priya Nair"], decisions: 2, tasks: 3)),
            meeting(L("Conversa com a Atlas", "Call with Atlas"), at(16, day: -1), .init(people: ["Carla Nunes", "Rui Prado"], decisions: 1)),
            meeting(L("Semanal de design", "Weekly design"), at(10, day: -3), .init(people: ["Marina Alves", "Sam Lee", "Bia Rocha", "Theo Brandt", "Lia Dias"], tasks: 5)),
            meeting(L("Entrevista: Bia", "Interview: Bia"), at(14, day: -11), .init(people: ["Bia Rocha"], minutes: 40)),
        ]), place: "")
    }

    static var meeting: WidgetModel {
        WidgetModel(title: L("Preço da beta", "Price of the beta"), serviceName: "Granola", serviceID: "granola", content: .document(markdown: L(
            """
            O grupo comparou três preços e ficou com o mais simples: um plano só, por mês, com desconto no ano.

            ### Decisões
            - Um plano, R$ 49 por mês
            - Quem está na beta não paga até março

            ### Próximos passos
            - Ana escreve a página até terça
            - Theo confere a cobrança em dólar
            - Priya avisa a lista
            """,
            """
            The group compared three prices and kept the simplest one: a single plan, by the month, cheaper by the year.

            ### Decisions
            - One plan, $9 a month
            - Whoever is in the beta pays nothing until March

            ### Next steps
            - Ana writes the page by Tuesday
            - Theo checks the billing in dollars
            - Priya tells the list
            """
        )), openURL: link("meeting"), place: "", about: meeting(
            L("Preço da beta", "Price of the beta"), at(11), .init(people: ["Theo Brandt", "Ana Souza", "Priya Nair"], decisions: 2, tasks: 3, minutes: 35)
        ))
    }

    // MARK: - Media

    /// Pictures that every Mac has, so that the mosaic shows real ones.
    private static var pictures: [URL] {
        let folder = URL(fileURLWithPath: "/System/Library/Desktop Pictures")
        let found = [folder.appending(path: ".thumbnails"), folder].flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { ["heic", "jpg", "png"].contains($0.pathExtension.lowercased()) }.sorted { $0.path < $1.path }
        }
        let spare = URL(fileURLWithPath: "/System/Library/CoreServices/DefaultDesktop.heic")
        return Array(found.prefix(6)) + Array(repeating: spare, count: max(6 - found.count, 0))
    }

    private static func gallery(_ items: [WidgetModel.Media], _ title: String) -> WidgetModel {
        WidgetModel(title: title, serviceName: "Higgsfield", serviceID: "higgsfield", content: .media(items), openURL: link("higgsfield"))
    }

    static var media: WidgetModel {
        let pictures = pictures
        let video = link("video.mp4") ?? pictures[0]
        return gallery([
            .init(kind: .image, url: pictures[0], caption: L("Serra ao amanhecer", "Hills at dawn")),
            .init(kind: .video, url: video, caption: L("Travelling lento", "A slow pan"), posterURL: pictures[1], duration: 8),
            .init(kind: .image, url: pictures[2]), .init(kind: .image, url: pictures[3]), .init(kind: .image, url: pictures[4]),
            .init(kind: .image, url: pictures[5]), .init(kind: .image, url: pictures[0].appending(path: "x")),
        ], L("serra ao amanhecer, luz baixa", "hills at dawn, low light"))
    }

    static var making: WidgetModel {
        let pictures = pictures
        return gallery([
            .init(kind: .video, url: URL(string: "job:1") ?? pictures[0], caption: L("Travelling lento", "A slow pan"), state: .making(progress: 0.64)),
            .init(kind: .image, url: pictures[1]),
            .init(kind: .image, url: URL(string: "job:2") ?? pictures[0], state: .making(progress: nil)),
            .init(kind: .image, url: URL(string: "job:3") ?? pictures[0], state: .failed),
        ], L("serra ao amanhecer, luz baixa", "hills at dawn, low light"))
    }

    static var sounds: WidgetModel {
        gallery([L("Trilha calma", "Calm track"), L("Narração, versão 2", "Narration, take 2")].enumerated().compactMap { index, title in
            link("sound-\(index).mp3").map { .init(kind: .audio, url: $0, caption: title, duration: index == 0 ? 42 : 31) }
        }, L("vídeo de abertura", "opening video"))
    }

    // MARK: - Numbers

    private static func number(_ figure: WidgetModel.Figure, _ name: String, _ id: String, _ title: String) -> WidgetModel {
        WidgetModel(title: title, serviceName: name, serviceID: id, content: .table(columns: [], rows: []), openURL: link("number"), figure: figure)
    }

    private static var days: [String] { (0..<14).map { L("\($0 + 2) jan", "Jan \($0 + 2)") } }

    static var number: WidgetModel {
        let title = L("Receita de janeiro", "Revenue in January")
        return number(.init(
            style: .number, label: title, value: 48_230, change: 12.4, isRelative: true, isGood: true, prefix: L("R$ ", "$"),
            points: zip(days, [31, 30, 33, 32, 35, 38, 36, 39, 41, 40, 43, 44, 46, 48.2]).map { .init($0, $1 * 1000) }
        ), "Stripe", "stripe", title)
    }

    static var line: WidgetModel {
        let title = L("Novas contas por dia", "New accounts by day")
        return number(.init(
            style: .line, label: title, points: zip(days, [18, 22, 19, 27, 31, 24, 20, 35, 42, 39, 47, 44, 58, 63]).map { .init($0, $1) }
        ), "Supabase", "supabase", title)
    }

    static var users: WidgetModel {
        let title = L("Usuários ativos por dia", "Daily active users")
        return number(.init(
            style: .line, label: title, points: zip(days, [412, 438, 401, 377, 460, 498, 512, 505, 489, 530, 561, 548, 602, 634]).map { .init($0, $1) }
        ), "PostHog", "posthog", title)
    }

    static var bars: WidgetModel {
        let title = L("Visitas por país", "Visits by country")
        return number(.init(style: .bars, label: title, points: [
            .init(L("Brasil", "Brazil"), 1840), .init("Portugal", 920), .init(L("Estados Unidos", "United States"), 760), .init(L("Alemanha", "Germany"), 410),
            .init(L("México", "Mexico"), 330), .init(L("Japão", "Japan"), 150),
        ]), "Cloudflare", "cloudflare", title)
    }

    // MARK: - Everything else

    static var table: WidgetModel {
        WidgetModel(title: L("Clientes", "Customers"), serviceName: "Airtable", serviceID: "airtable", content: .table(
            columns: [L("Cliente", "Customer"), L("Plano", "Plan"), L("Pessoas", "People"), L("Por mês", "Per month"), L("Desde", "Since")],
            rows: [
                ["Atlas", L("Anual", "Yearly"), "24", L("R$ 1.176", "$216"), L("12 mar", "Mar 12")],
                ["Bistrô Lia", L("Mensal", "Monthly"), "3", L("R$ 147", "$27"), L("2 nov", "Nov 2")],
                ["Norte Studio", L("Anual", "Yearly"), "11", L("R$ 539", "$99"), L("30 jul", "Jul 30")],
                ["Pinho & Rocha", L("Teste", "Trial"), "6", L("R$ 0", "$0"), L("9 jan", "Jan 9")],
            ]
        ), openURL: link("table"))
    }

    static var fields: WidgetModel {
        WidgetModel(title: L("api-producao", "api-production"), serviceName: "Vercel", serviceID: "vercel", content: .fields([
            .init(label: L("Estado", "Status"), value: L("Pronto", "Ready")), .init(label: L("Ramo", "Branch"), value: "main"),
            .init(label: L("Duração", "Duration"), value: "1 min 12 s"), .init(label: L("Endereço", "Address"), value: "https://example.com/deploy"),
            .init(label: L("Autor", "Author"), value: "Theo Brandt"),
        ]), openURL: link("vercel"))
    }

    static var list: WidgetModel {
        let names = [
            L("Loja principal", "Main shop"), L("Painel interno", "Internal dashboard"), L("Página da beta", "Beta page"), L("Documentação", "Documentation"),
            L("Serviço de imagens", "Image service"), L("Fila de e-mails", "Mail queue"), "Webhooks", L("Site antigo", "Old site"),
        ]
        return WidgetModel(title: L("Projetos", "Projects"), serviceName: "Sentry", serviceID: "sentry", content: .list(names.enumerated().map { index, name in
            .init(
                id: "\(index)", title: name, subtitle: index == 1 ? L("3 erros novos", "3 new errors") : nil, colorHex: index == 1 ? "#F87171" : "#34D399",
                url: link("p\(index)"), date: at(14, 38 - index * 4, day: index > 4 ? -index : 0)
            )
        }), openURL: link("sentry"))
    }

    // MARK: - What is about to be sent

    static var sentMessage: JSONValue {
        ["channel_id": .string(L("#lancamento", "#launch")), "message": .string(L(
            "A beta abre na *quinta, 21*. O roteiro está em https://example.com/plano e o @Theo responde dúvidas.",
            "The beta opens on *Thursday, 21*. The plan is at https://example.com/plan and @Theo answers questions."
        ))]
    }

    static var sentMail: JSONValue {
        [
            "to": ["carla@atlas.example"], "cc": ["Rui Prado <rui@atlas.example>"],
            "subject": .string(L("Re: Contrato da Atlas, versão final", "Re: Atlas contract, final version")),
            "body": .string(L(
                "Oi, Carla.\n\nEstá tudo certo com os prazos. Assino hoje à tarde e já aviso o time.\n\nAbraço,\nMarina",
                "Hi Carla,\n\nThe dates are all fine. I will sign this afternoon and tell the team.\n\nBest,\nMarina"
            )),
        ]
    }

    static var sentEvent: JSONValue {
        func iso(_ date: Date) -> JSONValue { .string(date.formatted(.iso8601)) }
        return [
            "summary": .string(L("Preço da beta", "Price of the beta")), "start": ["dateTime": iso(at(16))], "end": ["dateTime": iso(at(16, 45))],
            "attendees": ["ana@example.com", "theo@example.com"], "location": .string(L("Sala 3", "Room 3")), "addGoogleMeetUrl": true,
        ]
    }

    static var sentIssue: JSONValue {
        [
            "title": .string(L("O notch some depois da suspensão", "The notch is gone after sleep")), "team": "Nocthly", "priority": 2, "labels": ["Bug"],
            "assignee": "theo@example.com", "description": .string(L(
                "Acontece com um monitor externo ligado e a tampa fechada por mais de **10 minutos**.",
                "It happens with an external display and the lid closed for more than **10 minutes**."
            )),
        ]
    }

    static var sentPage: JSONValue {
        ["parent": ["page_id": "2c81f0a09b3e4c1d8a77"], "pages": [[
            "icon": "🎤", "properties": ["title": .string(L("Perguntas da imprensa", "Questions from the press"))], "content": .string(L(
                "## O que é\nUm copiloto que mora no notch.\n\n## Quando abre\n- Beta na quinta, 21\n- Todo mundo em março",
                "## What it is\nA copilot that lives in the notch.\n\n## When it opens\n- Beta on Thursday, 21\n- Everyone in March"
            )),
        ]]]
    }

    static var sentReminder: JSONValue {
        [
            "title": .string(L("Assinar o contrato da Atlas", "Sign the Atlas contract")), "due": .string("2027-01-15T17:30"),
            "notes": .string(L("Está no e-mail da Carla.", "It is in Carla's mail.")),
        ]
    }
}
