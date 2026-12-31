import Foundation
import NocthlyCore
import Testing
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import NocthlyMeetings

/// A controller surrounded by fakes, and everything it said.
final class Studio: Sendable {
    let clock = ManualClock()
    let transcriber = FakeTranscriber()
    let detector = FakeDetector()
    let meetings: FakeMeetings
    let notes = FakeNotes()
    var projects: FakeProjects { FakeProjects(meetings: meetings) }
    let text: FakeText
    let capture = FakeCapture(windows: [
        WindowSnapshot(id: 7, title: "Zoom Meeting", bundleID: "us.zoom.xos", frame: CGRect(x: 0, y: 0, width: 1200, height: 800)),
    ])
    let settings: MutexBox<AppSettings>
    let answers: MutexBox<[MeetingAnswerRequest]>
    let mentions: MutexBox<[MeetingMention]>
    let control: MeetingController
    private let listening: Task<Void, Never>

    static let zoom = DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom", title: "Revisão de lançamento")

    init(
        records: [MeetingRecord] = [], calendar: FakeCalendar = FakeCalendar(), text: FakeText = FakeText(Studio.goodModel),
        meetings: FakeMeetings? = nil, glossary: FakeGlossary? = nil, lastWords: TranscriptEvent? = nil, configure: (inout AppSettings) -> Void = { _ in },
        answerer: @escaping MeetingAnswerer = { _, _ in MeetingAnswer(text: "Ficou em 0,8%.", sources: ["Notion: Métricas"]) }
    ) {
        var settings = AppSettings()
        settings.general.userName = "Ryan"
        settings.meetings.locale = "pt-BR"
        // Tests about the screen turn it on.
        settings.meetings.capturesSharedScreen = false
        configure(&settings)
        let box = MutexBox(settings)
        let answers = MutexBox<[MeetingAnswerRequest]>([])
        self.settings = box
        self.answers = answers
        self.text = text
        self.meetings = meetings ?? FakeMeetings(records)
        let heard: any MeetingTranscribing = if let lastWords {
            FinishingTranscriber(base: transcriber, lastWords: lastWords)
        } else {
            transcriber
        }
        control = MeetingController(
            transcriber: heard, detector: detector, meetings: self.meetings, notes: notes, projects: FakeProjects(meetings: self.meetings),
            text: text, capture: capture,
            screenTools: capture.tools, calendar: calendar, glossary: glossary, settings: { box.withLock { $0 } }, clock: clock,
            answerer: { request, partial in
                answers.withLock { $0.append(request) }
                return try await answerer(request, partial)
            }
        )
        let mentions = MutexBox<[MeetingMention]>([])
        self.mentions = mentions
        let stream = control.mentions()
        listening = Task { for await mention in stream { mentions.withLock { $0.append(mention) } } }
    }

    deinit { listening.cancel() }

    /// A model that does everything right.
    static let goodModel: FakeText.Handler = { request in
        switch request.purpose {
        case .quick:
            return #"{"called": true, "question": "Quanto ficou a taxa de erro?"}"#
        case .summary where request.system.contains("\"insights\""):
            return #"{"insights": [{"kind": "action_item", "text": "Gravar o vídeo de demonstração", "owner": "Ryan", "time": "00:05"}]}"#
        case .summary:
            return "## Resumo\nO time confirmou o lançamento.\n## Decisões\n- Lançar na quinta"
        case .assistant, .meetingAnswer:
            return "Resposta pela transcrição."
        }
    }

    var live: LiveMeeting? {
        get async {
            for await value in control.live() { return value }
            return nil
        }
    }

    func eventuallyLive(
        _ what: String, _ location: SourceLocation = #_sourceLocation, _ condition: @escaping (LiveMeeting) -> Bool
    ) async {
        await eventually(what, location) { await self.live.map(condition) ?? false }
    }

    /// The message follows the language, which another suite may switch at any moment, so tests compare the reason.
    func eventuallyWarns(_ problem: MeetingProblem?, _ location: SourceLocation = #_sourceLocation) async {
        await eventually("the warning \(problem.map(String.init(describing:)) ?? "to clear")", location) {
            let warning = await self.live?.warning
            return await self.control.warning == problem && (warning == nil) == (problem == nil)
        }
    }

    func eventuallyFails(_ problem: MeetingProblem, _ location: SourceLocation = #_sourceLocation) async {
        await eventually("the failure \(problem)", location) {
            guard case .failed(let message)? = await self.live?.status else { return false }
            return await self.control.failure == problem && !message.isEmpty
        }
    }

    func eventuallyGone(_ location: SourceLocation = #_sourceLocation) async {
        await eventually("the meeting to leave the screen", location) { await self.live == nil }
    }

    /// Starts and waits until the transcriber is listening.
    @discardableResult
    func begin(_ call: DetectedMeeting? = Studio.zoom, event: CalendarEvent? = nil, project: UUID? = nil) async throws -> UUID {
        let count = transcriber.requests.count
        let id = try await control.start(call, event: event, project: project)
        await eventually("a transcription") { self.transcriber.requests.count > count }
        transcriber.send(.listening)
        await eventuallyLive("listening") { $0.status == .listening }
        return id
    }

    func say(_ source: AudioSource, _ text: String, at time: TimeInterval, for length: TimeInterval = 3) async {
        transcriber.say(source, text, at: time, for: length)
        let text = SpeechText.tidy(text)
        // Said now, not the same words said before.
        await eventuallyLive("\"\(text)\"") { $0.record.segments.contains { $0.end > time && $0.text.contains(text) } }
    }
}

extension MeetingController {
    var warning: MeetingProblem? {
        current.flatMap { $0.storageProblem ?? $0.languageProblem ?? $0.transcriberProblem ?? $0.modelProblem ?? $0.screenProblem }
    }
    var failure: MeetingProblem? {
        switch current?.phase {
        case .failed(let problem)?, .incomplete(let problem)?: problem
        default: nil
        }
    }
}
