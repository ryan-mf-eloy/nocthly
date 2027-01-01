import Foundation
import NocthlyCore
import NocthlyDemo

/// Content for the scenes, richer than the shared demo. All names are invented.
nonisolated enum MeetingSamples {
    static let clock = MeetingsClock.fixed(DemoData.now, timeZone: TimeZone(identifier: "America/Sao_Paulo"))

    private static func id(_ number: Int) -> UUID {
        UUID(uuidString: "00000000-0000-4000-8000-" + String(repeating: "0", count: max(12 - String(number).count, 0)) + String(number)) ?? UUID()
    }

    // MARK: The meeting going on

    static var segments: [TranscriptSegment] {
        [
            line(400, .others, "Priya", L("Do lado de suporte, a dúvida é quem cobre o primeiro fim de semana.", "On the support side, the question is who covers the first weekend."), 1105),
            line(401, .others, "Theo", L("Eu posso no sábado. Domingo ainda está aberto.", "I can do Saturday. Sunday is still open."), 1118),
            line(402, .me, nil, L("Vamos fechar isso até amanhã, então.", "Let's settle that by tomorrow, then."), 1126),
            line(403, .others, "Marina", L("Sobre a data: mantemos quinta, mesmo sem o painel novo?", "About the date: do we keep Thursday, even without the new dashboard?"), 1222),
            line(404, .me, nil, L("Mantemos. O painel entra na versão seguinte.", "We keep it. The dashboard goes into the next version."), 1236),
        ] + DemoData.segments
    }

    static var insights: [MeetingInsight] {
        DemoData.insights + [
            MeetingInsight(id: id(210), kind: .actionItem, text: L("Definir quem cobre o suporte no domingo", "Decide who covers support on Sunday"), owner: "Theo", time: 1126),
            MeetingInsight(id: id(211), kind: .decision, text: L("Painel novo fica para a próxima versão", "The new dashboard moves to the next version"), time: 1236),
            MeetingInsight(id: id(212), kind: .fact, text: L("Meta de erro do beta: abaixo de 1%", "Beta error target: below 1%"), time: 1410),
        ]
    }

    /// What was shown, with the pictures written where the demo keeps them.
    static func shots(for meetingID: UUID) -> [MeetingShot] {
        let slides: [(time: TimeInterval, text: String, bars: [Int], accent: (UInt8, UInt8, UInt8))] = [
            (1128, L("Escala de suporte", "Support schedule"), [90, 120, 80, 140, 60, 110], (18, 165, 148)),
            (1240, L("Plano de lançamento", "Launch plan"), [60, 90, 120, 150, 180, 210], (124, 108, 242)),
            (1412, L("Taxa de erro por semana", "Error rate per week"), [210, 180, 170, 130, 110, 70], (217, 84, 77)),
        ]
        let folder = DemoMeetings([]).folder(for: meetingID)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return slides.enumerated().map { index, slide in
            let name = "slide-\(index).bmp"
            try? SampleImage.chart(bars: slide.bars, accent: slide.accent).write(to: folder.appending(path: name))
            return MeetingShot(id: id(500 + index), fileName: name, time: slide.time, recognizedText: slide.text)
        }
    }

    static func live(status: LiveMeeting.Status = .listening, _ change: (inout LiveMeeting) -> Void = { _ in }) -> LiveMeeting {
        var live = DemoData.live
        live.record.segments = segments
        live.record.insights = insights
        live.record.shots = shots(for: DemoData.meetingID)
        live.status = status
        live.snapshots = .taking
        if status != .listening {
            live.volatile = [:]
            live.levels = [:]
        }
        change(&live)
        return live
    }

    // MARK: The day

    /// Friday at 10:42, with the next meeting in twelve minutes.
    static var events: [CalendarEvent] {
        func event(_ id: String, _ title: String, _ start: Double, _ minutes: Double, _ color: String, _ people: [String] = [], _ url: String? = nil) -> CalendarEvent {
            let start = DemoData.now.addingTimeInterval(start * 60)
            return CalendarEvent(
                id: id, title: title, start: start, end: start.addingTimeInterval(minutes * 60), calendarName: "", colorHex: color,
                attendees: people, joinURL: url.flatMap(URL.init(string:))
            )
        }
        return [
            event("s1", L("Weekly de design", "Design weekly"), 12, 45, "#A79BFF", ["Marina Alves", "Theo Brandt", "Priya Nair"], "https://meet.google.com/abc-defg-hij"),
            event("s2", L("Almoço com Sam", "Lunch with Sam"), 108, 75, "#6FCF97"),
            event("s3", L("Preços com vendas", "Pricing with sales"), 258, 45, "#4C8DF6", ["Priya Nair", "Jonas Weber"], "https://example.zoom.us/j/1"),
            event("s4", L("1:1 com Theo", "1:1 with Theo"), 348, 30, "#F2C46D", ["Theo Brandt"], "https://teams.microsoft.com/l/meetup-join/1"),
        ]
    }

    /// The next one waits for an answer, and so does the last one.
    static var invitations: [CalendarEvent] {
        var events = events
        events[0].reply = .pending
        events[2].reply = .accepted
        events[3].reply = .pending
        return events
    }

    /// The week around that Friday, and something of the weeks beside it.
    static var month: [CalendarEvent] {
        let calendar = clock.calendar, today = calendar.startOfDay(for: clock.now())
        func event(
            _ id: String, _ title: String, _ day: Int, _ hour: Double, _ minutes: Double, _ color: String, _ people: [String] = [],
            _ url: String? = nil, days: Int = 0, _ change: (inout CalendarEvent) -> Void = { _ in }
        ) -> CalendarEvent {
            let date = calendar.date(byAdding: .day, value: day, to: today) ?? today
            let start = date.addingTimeInterval(hour * 3600)
            let end = days > 0 ? calendar.date(byAdding: .day, value: days, to: date) ?? start : start.addingTimeInterval(minutes * 60)
            var event = CalendarEvent(
                id: id, title: title, start: start, end: end, isAllDay: days > 0, calendarName: "", colorHex: color, attendees: people,
                joinURL: url.flatMap(URL.init(string:))
            )
            change(&event)
            return event
        }
        let violet = "#A79BFF", green = "#6FCF97", blue = "#4C8DF6", amber = "#F2C46D", pink = "#F28BB0", team = ["Marina Alves", "Theo Brandt", "Priya Nair"]
        let daily = (-4...10).filter { ![1, 2, 8, 9].contains($0) }.map {
            event("d\($0)", "Daily", $0, 9.5, 20, violet, team, "https://meet.google.com/abc-defg-hij")
        }
        return events + daily + [
            event("m1", L("Semana de foco", "Focus week"), -4, 0, 0, green, days: 3),
            event("m2", L("Marina de férias", "Marina on vacation"), -1, 0, 0, pink, days: 6) { $0.isShared = true },
            event("m3", L("Planejamento", "Planning"), -4, 10, 90, blue, team),
            event("m4", L("Entrevista", "Interview"), -4, 14, 60, amber, ["Jonas Weber"], "https://example.zoom.us/j/2"),
            event("m5", L("Revisão do beta", "Beta review"), -3, 11, 60, violet, team),
            event("m6", L("Dentista", "Dentist"), -3, 15, 45, green),
            event("m7", L("Roteiro do vídeo", "Video script"), -2, 10, 120, blue, ["Priya Nair"]),
            event("m8", L("Suporte", "Support"), -2, 11, 45, amber, ["Theo Brandt"]),
            event("m9", L("Orçamento", "Budget"), -2, 14.5, 60, violet, ["Jonas Weber"]),
            event("m10", L("Pesquisa com clientes", "Customer research"), -1, 13, 90, blue, team) { $0.reply = .pending },
            event("m11", L("Demo para vendas", "Demo for sales"), 0, 12, 60, blue, ["Jonas Weber"]) { $0.reply = .pending },
            event("m12", L("Retrospectiva", "Retrospective"), 3, 16, 60, violet, team),
            event("m13", L("Lançamento", "Launch"), 6, 10, 60, pink, team), event("m14", L("Almoço do time", "Team lunch"), 6, 12.5, 90, green, team),
            event("m15", L("1:1 com Sam", "1:1 with Sam"), 11, 15, 30, amber, ["Sam"]), event("m16", L("Viagem", "Trip"), 12, 0, 0, green, days: 3),
            event("m17", L("Conselho", "Board"), -9, 10, 120, blue, team), event("m18", L("Médico", "Doctor"), -11, 8, 45, green),
        ]
    }

    // MARK: Past meetings

    static let pastID = DemoData.pastMeeting.id
    static let silentID = id(33)

    static var past: MeetingRecord {
        var meeting = DemoData.pastMeeting
        meeting.summary = L(
            """
            ## Resumo
            O lançamento fica na quinta e o painel novo passa para a próxima versão. O único risco é a taxa de erro do beta, que caiu depois da correção de sincronização.

            O suporte do primeiro fim de semana ainda precisa de alguém no domingo.

            ## Decisões
            - Lançamento mantido para quinta-feira
            - Painel novo fica para a próxima versão

            ## Tarefas
            - Você: gravar o vídeo de demonstração
            - Theo: definir quem cobre o suporte no domingo

            ## Perguntas em aberto
            - O vídeo sai com legenda em inglês? [23:21]
            """,
            """
            ## Summary
            The launch stays on Thursday and the new dashboard moves to the next version. The only risk is the beta error rate, which dropped after the sync fix.

            Support for the first weekend still needs somebody on Sunday.

            ## Decisions
            - Launch stays on Thursday
            - The new dashboard moves to the next version

            ## Action items
            - You: record the demo video
            - Theo: decide who covers support on Sunday

            ## Open questions
            - Does the video ship with English captions? [23:21]
            """
        )
        var record = MeetingRecord(meeting: meeting, segments: segments, insights: insights.filter { $0.kind != .question && $0.kind != .fact })
        for index in record.insights.indices where record.insights[index].kind == .actionItem {
            record.insights[index].isDone = record.insights[index].owner == "Theo"
        }
        return record
    }

    static var withoutSummary: MeetingRecord {
        MeetingRecord(meeting: meeting(33, L("Conversa com fornecedor", "Vendor call"), "FaceTime", daysAgo: 3, minutes: 24, ["Jonas Weber"]), segments: DemoData.segments)
    }

    static var history: [MeetingRecord] {
        func record(_ meeting: Meeting, tasks: Int = 0, decisions: Int = 0) -> MeetingRecord {
            let insights = (0..<tasks).map { MeetingInsight(kind: .actionItem, text: "\($0)", time: 0) } + (0..<decisions).map { MeetingInsight(kind: .decision, text: "\($0)", time: 0) }
            return MeetingRecord(meeting: meeting, insights: insights)
        }
        return [
            record(meeting(30, L("Papo semanal com Marina", "Weekly chat with Marina"), "FaceTime", daysAgo: 0, hoursAgo: 1.6, minutes: 28, ["Marina Alves"], calendar: "#A79BFF"), tasks: 3),
            past,
            record(meeting(32, L("Entrevista com cliente", "Customer interview"), "Zoom", daysAgo: 2, minutes: 46, ["Lia Prado", "Theo Brandt"], in: DemoData.clientProjectID, calendar: "#4C8DF6"), decisions: 1),
            withoutSummary,
            record(meeting(34, L("Demonstração para vendas", "Demo for sales"), "Microsoft Teams", daysAgo: 8, minutes: 61, ["Priya Nair", "Jonas Weber", "Sam Ito", "Lia Prado"], in: DemoData.clientProjectID, calendar: "#6FCF97"), tasks: 1),
            record(meeting(35, L("Suporte do beta", "Beta support"), "Slack", daysAgo: 11, minutes: 17, ["Theo Brandt"], in: DemoData.launchProjectID)),
        ]
    }

    /// The next one, already in its third week.
    static var series: (events: [CalendarEvent], records: [MeetingRecord]) {
        var next = events
        next[0].id = "weekly@3"
        let earlier = [(41, 7.0, "weekly@2"), (42, 14.0, "weekly@1")].map { number, days, event in
            var meeting = meeting(number, next[0].title, "Google Meet", daysAgo: days, minutes: 41, next[0].attendees, calendar: next[0].colorHex)
            meeting.event?.id = event
            return MeetingRecord(meeting: meeting)
        }
        return (next, earlier + history)
    }

    /// Where the calls and events belong, as the meetings before them would tell.
    static var places: [String: UUID] {
        ["s1": DemoData.launchProjectID, "s3": DemoData.clientProjectID, call.bundleID: DemoData.launchProjectID]
    }

    static var call: DetectedMeeting {
        DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: L("Alinhamento de design", "Design sync"))
    }

    /// In an app without a mark in the catalog.
    static var appCall: DetectedMeeting {
        DetectedMeeting(bundleID: "com.apple.FaceTime", appName: "FaceTime", title: L("Papo semanal", "Weekly chat"))
    }

    private static func line(_ number: Int, _ source: AudioSource, _ speaker: String?, _ text: String, _ start: TimeInterval) -> TranscriptSegment {
        TranscriptSegment(id: id(number), source: source, speaker: speaker, text: text, start: start, end: start + 6)
    }

    private static func meeting(
        _ number: Int, _ title: String, _ app: String, daysAgo: Double, hoursAgo: Double = 0, minutes: Double, _ people: [String],
        in project: UUID? = nil, calendar: String? = nil
    ) -> Meeting {
        let start = DemoData.now.addingTimeInterval(-daysAgo * 86_400 - hoursAgo * 3600)
        // The clocks of people never start with the event.
        let event = calendar.map { color in
            LinkedEvent(id: "p\(number)", title: title, start: start.addingTimeInterval(-180), end: start.addingTimeInterval(1800), calendarName: "", colorHex: color)
        }
        return Meeting(
            id: id(number), title: title, appName: app, startedAt: start, endedAt: start.addingTimeInterval(minutes * 60), attendees: people,
            event: event, language: "pt-BR", projectID: project
        )
    }
}

/// A meeting that stays as given, with an answer that may never end.
nonisolated struct SampleMeetingControl: MeetingControlling {
    var current: LiveMeeting?
    var call: DetectedMeeting?
    var answer = ""
    var finishesAnswer = true
    /// What the app thinks the call is.
    var event: CalendarEvent?
    /// By the id of an event or the program of a call.
    var places: [String: UUID] = [:]

    func live() -> AsyncStream<LiveMeeting?> { AsyncStream { $0.yield(current) } }
    func mentions() -> AsyncStream<MeetingMention> { AsyncStream { _ in } }
    func detected() -> AsyncStream<DetectedMeeting?> { AsyncStream { $0.yield(call) } }
    func suggestedEvent(for meeting: DetectedMeeting?) -> CalendarEvent? { event }
    func suggestedProject(for meeting: DetectedMeeting?, event: CalendarEvent?) -> UUID? {
        [event?.id, meeting?.bundleID].compactMap(\.self).compactMap { places[$0] }.first
    }
    func start(_ meeting: DetectedMeeting?, event: CalendarEvent?, project: UUID?) -> UUID { DemoData.meetingID }
    func stop() {}
    func takeShot() {}
    func setSnapshots(_ isOn: Bool) {}
    func ask(_ question: String, about meetingID: UUID) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(answer)
            if finishesAnswer { continuation.finish() }
        }
    }
    func summarize(meetingID: UUID) {}
}

/// Permissions as a scene needs them.
nonisolated struct SamplePermissions: PermissionsService {
    var statuses: [PermissionKind: PermissionStatus] = [:]

    func status(of kind: PermissionKind) -> PermissionStatus { statuses[kind] ?? .granted }
    func request(_ kind: PermissionKind) -> PermissionStatus { .granted }
    func openSettings(for kind: PermissionKind) {}
}

/// Storage that cannot be read.
nonisolated struct UnreadableMeetings: MeetingsRepository {
    struct Failure: LocalizedError {
        var errorDescription: String? { L("O arquivo de dados está em uso por outro programa.", "The data file is in use by another program.") }
    }

    func meetings(in projectID: UUID?, limit: Int) throws -> [Meeting] { throw Failure() }
    func record(id: UUID) throws -> MeetingRecord? { throw Failure() }
    func save(_ meeting: Meeting) throws { throw Failure() }
    func append(_ segments: [TranscriptSegment], to meetingID: UUID) throws { throw Failure() }
    func save(_ insight: MeetingInsight, in meetingID: UUID) throws { throw Failure() }
    func save(_ shot: MeetingShot, in meetingID: UUID) throws { throw Failure() }
    func deleteInsight(id: UUID, from meetingID: UUID) throws { throw Failure() }
    func delete(id: UUID) throws { throw Failure() }
    func deleteShot(id: UUID, from meetingID: UUID) throws { throw Failure() }
    func search(_ query: String, in projectID: UUID?, limit: Int) throws -> [(meeting: Meeting, segment: TranscriptSegment)] { throw Failure() }
    func folder(for meetingID: UUID) throws -> URL { throw Failure() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}
