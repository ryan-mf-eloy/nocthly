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

    static func shots(for meetingID: UUID, in meetings: any MeetingsRepository) -> [MeetingShot] {
        let slides: [(time: TimeInterval, text: String, bars: [Int], accent: (UInt8, UInt8, UInt8))] = [
            (1128, L("Escala de suporte", "Support schedule"), [90, 120, 80, 140, 60, 110], (18, 165, 148)),
            (1240, L("Plano de lançamento", "Launch plan"), [60, 90, 120, 150, 180, 210], (124, 108, 242)),
            (1412, L("Taxa de erro por semana", "Error rate per week"), [210, 180, 170, 130, 110, 70], (217, 84, 77)),
        ]
        guard let folder = try? meetings.folder(for: meetingID) else { return [] }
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
        live.status = status
        if status != .listening {
            live.volatile = [:]
            live.levels = [:]
        }
        change(&live)
        return live
    }

    // MARK: Past meetings

    static let pastID = DemoData.pastMeeting.id
    static let silentID = id(33)

    static var past: MeetingRecord {
        var record = MeetingRecord(meeting: DemoData.pastMeeting, segments: segments, insights: insights)
        for index in record.insights.indices where record.insights[index].kind == .actionItem {
            record.insights[index].isDone = record.insights[index].owner == "Theo"
        }
        return record
    }

    static var withoutSummary: MeetingRecord {
        MeetingRecord(meeting: meeting(33, L("Conversa com fornecedor", "Vendor call"), "FaceTime", daysAgo: 3, minutes: 24, nil), segments: DemoData.segments)
    }

    static var history: [MeetingRecord] {
        let meetings = [
            meeting(30, L("Papo semanal com Marina", "Weekly chat with Marina"), "FaceTime", daysAgo: 0, hoursAgo: 1.6, minutes: 28, L("Marina assume a página de preços e a revisão dos textos.", "Marina takes the pricing page and the copy review.")),
            meeting(31, L("Suporte do beta", "Beta support"), "Slack", daysAgo: 1, hoursAgo: 3, minutes: 17, L("Três relatos de falha na sincronização, todos corrigidos.", "Three reports of sync failures, all fixed.")),
            meeting(32, L("Entrevista com cliente", "Customer interview"), "Zoom", daysAgo: 2, minutes: 46, L("Quer usar sem mouse e pediu atalhos para tudo.", "Wants to work without a mouse and asked for shortcuts for everything.")),
            meeting(34, L("Demonstração para o time de vendas", "Demo for the sales team"), "Microsoft Teams", daysAgo: 8, minutes: 61, L("A demonstração convenceu. Falta um roteiro de cinco minutos.", "The demo worked. A five minute script is missing.")),
        ]
        return meetings.map { MeetingRecord(meeting: $0) } + [past, withoutSummary]
    }

    static var call: DetectedMeeting {
        DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: L("Alinhamento de design", "Design sync"))
    }

    private static func line(_ number: Int, _ source: AudioSource, _ speaker: String?, _ text: String, _ start: TimeInterval) -> TranscriptSegment {
        TranscriptSegment(id: id(number), source: source, speaker: speaker, text: text, start: start, end: start + 6)
    }

    private static func meeting(
        _ number: Int, _ title: String, _ app: String, daysAgo: Double, hoursAgo: Double = 0, minutes: Double, _ summary: String?
    ) -> Meeting {
        let start = DemoData.now.addingTimeInterval(-daysAgo * 86_400 - hoursAgo * 3600)
        return Meeting(id: id(number), title: title, appName: app, startedAt: start, endedAt: start.addingTimeInterval(minutes * 60), summary: summary ?? "")
    }
}

/// A meeting that stays as given, with an answer that may never end.
nonisolated struct SampleMeetingControl: MeetingControlling {
    var current: LiveMeeting?
    var call: DetectedMeeting?
    var answer = ""
    var finishesAnswer = true

    func live() -> AsyncStream<LiveMeeting?> { AsyncStream { $0.yield(current) } }
    func mentions() -> AsyncStream<MeetingMention> { AsyncStream { _ in } }
    func detected() -> AsyncStream<DetectedMeeting?> { AsyncStream { $0.yield(call) } }
    func start(_ meeting: DetectedMeeting?, event: CalendarEvent?) -> UUID { DemoData.meetingID }
    func stop() {}
    func takeShot() {}
    func ask(_ question: String, about meetingID: UUID) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(answer)
            if finishesAnswer { continuation.finish() }
        }
    }
    func summarize(meetingID: UUID) {}
}

/// Storage that cannot be read.
nonisolated struct UnreadableMeetings: MeetingsRepository {
    struct Failure: LocalizedError {
        var errorDescription: String? { L("O arquivo de dados está em uso por outro programa.", "The data file is in use by another program.") }
    }

    func meetings(limit: Int) throws -> [Meeting] { throw Failure() }
    func record(id: UUID) throws -> MeetingRecord? { throw Failure() }
    func save(_ meeting: Meeting) throws { throw Failure() }
    func append(_ segments: [TranscriptSegment], to meetingID: UUID) throws { throw Failure() }
    func save(_ insight: MeetingInsight, in meetingID: UUID) throws { throw Failure() }
    func save(_ shot: MeetingShot, in meetingID: UUID) throws { throw Failure() }
    func delete(id: UUID) throws { throw Failure() }
    func deleteShot(id: UUID, from meetingID: UUID) throws { throw Failure() }
    func search(_ query: String, limit: Int) throws -> [(meeting: Meeting, segment: TranscriptSegment)] { throw Failure() }
    func folder(for meetingID: UUID) throws -> URL { throw Failure() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}
