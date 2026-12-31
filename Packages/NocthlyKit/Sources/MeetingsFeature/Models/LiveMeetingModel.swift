import Foundation
import NocthlyCore
import NocthlyDesign
import Observation

/// Loudness of both sources. Apart from the rest, because it changes many times per second.
@Observable
final class LevelsModel {
    private(set) var me: Float = 0
    private(set) var others: Float = 0

    func receive(_ levels: [AudioSource: Float]) {
        let me = levels[.me] ?? 0, others = levels[.others] ?? 0
        if me != self.me { self.me = me }
        if others != self.others { self.others = others }
    }
}

/// The meeting going on. Every value of the service's stream comes through `receive`, which only touches what changed.
@Observable
final class LiveMeetingModel {
    /// Text still being recognised.
    nonisolated struct Draft: Hashable, Identifiable, Sendable {
        var source: AudioSource
        var text: String
        var startsTurn: Bool
        var id: AudioSource { source }
    }

    /// Someone called the person and it was not dismissed.
    struct Call: Hashable {
        enum Answer: Hashable {
            case searching
            case suggestion(String)
            /// The service explains why there is none.
            case unavailable(String)
        }

        var insight: MeetingInsight
        var answer: Answer
    }

    let meetingID: UUID
    private(set) var meeting: Meeting
    private(set) var status: LiveMeeting.Status
    private(set) var rows: [TranscriptRow] = []
    private(set) var drafts: [Draft] = []
    private(set) var shots: [MeetingShot] = []
    private(set) var warning: MeetingWarning?
    /// Grows whenever something is added at the end of the transcript.
    private(set) var tail = 0
    private(set) var isTakingShot = false
    private(set) var isStopping = false
    private(set) var isResuming = false
    private(set) var folder: URL?
    private(set) var destination: TranscriptDestination?
    /// Explanations for calls that got no answer, by insight.
    private var excuses: [UUID: String] = [:]

    let levels = LevelsModel()
    let insights: InsightsModel
    let ask: AskModel
    @ObservationIgnored private var segments: [TranscriptSegment] = []
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let notify: (NToastItem) -> Void

    init(_ live: LiveMeeting, services: AppServices, desk: MeetingsDesk, notify: @escaping (NToastItem) -> Void) {
        meetingID = live.record.meeting.id
        meeting = live.record.meeting
        status = live.status
        self.services = services
        self.notify = notify
        insights = InsightsModel(meetingID: live.record.meeting.id, services: services, desk: desk, notify: notify)
        ask = desk.ask(about: live.record.meeting.id, control: services.meetingControl)
        receive(live)
    }

    // MARK: Stream

    func receive(_ live: LiveMeeting) {
        guard live.record.meeting.id == meetingID else { return }
        if live.record.meeting != meeting { meeting = live.record.meeting }
        if live.status != status { status = live.status }
        if live.warning != warning { warning = live.warning }
        levels.receive(live.levels)
        insights.receive(live.record.insights)

        var grew = false
        if live.record.segments != segments || live.record.shots != shots {
            segments = live.record.segments
            if live.record.shots != shots {
                shots = live.record.shots
                if folder == nil { folder = try? services.meetings.folder(for: meetingID) }
            }
            rows = TranscriptRow.build(segments: segments, shots: shots)
            grew = true
        }
        let drafts = Self.drafts(live.volatile, after: rows.last)
        if drafts != self.drafts {
            self.drafts = drafts
            grew = true
        }
        if grew { tail += 1 }
    }

    nonisolated static func drafts(_ volatile: [AudioSource: String], after last: TranscriptRow?) -> [Draft] {
        var lastSource: AudioSource?
        if case .speech(let segment) = last?.content { lastSource = segment.source }
        return AudioSource.allCases.compactMap { source in
            guard let text = volatile[source]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            defer { lastSource = source }
            return Draft(source: source, text: text, startsTurn: source != lastSource)
        }
    }

    /// The service only tells here when it could not prepare an answer.
    func hear(_ mention: MeetingMention) {
        guard mention.meetingID == meetingID, let detail = mention.insight.detail else { return }
        excuses[mention.insight.id] = detail
    }

    // MARK: State

    var isListening: Bool { status == .listening }

    var isRunning: Bool {
        switch status {
        case .preparing, .listening: true
        case .failed: meeting.endedAt == nil
        case .finishing: false
        }
    }

    /// The latest call that was not dismissed.
    var call: Call? {
        guard let insight = insights.all.filter({ $0.kind == .mention && !$0.isDone }).max(by: { $0.time < $1.time }) else { return nil }
        if let answer = insight.detail, !answer.isEmpty { return Call(insight: insight, answer: .suggestion(answer)) }
        if let excuse = excuses[insight.id] { return Call(insight: insight, answer: .unavailable(excuse)) }
        return Call(insight: insight, answer: isRunning ? .searching : .unavailable(L("A reunião acabou antes da resposta.", "The meeting ended before the answer.")))
    }

    // MARK: Actions

    func go(to time: TimeInterval) {
        guard let row = TranscriptRow.row(at: time, in: rows) else { return }
        destination = TranscriptDestination(row.id, after: destination)
    }

    func dismissCall() async {
        guard let id = call?.insight.id else { return }
        await insights.setDone(true, for: id)
    }

    func rename(_ title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != meeting.title else { return }
        let old = meeting.title
        meeting.title = title
        do {
            try await MeetingEdits(meetings: services.meetings).rename(meetingID, to: title)
        } catch {
            meeting.title = old
            notify(.failure(error.localizedDescription))
        }
    }

    func takeShot() async {
        guard !isTakingShot else { return }
        isTakingShot = true
        defer { isTakingShot = false }
        do {
            try await services.meetingControl.takeShot()
            notify(.done(L("Imagem guardada na transcrição", "Image added to the transcript"), symbol: "camera"))
        } catch {
            let permissions = services.permissions
            if await permissions.status(of: .screenRecording) == .granted {
                notify(.failure(error.localizedDescription))
            } else {
                notify(.missing(L("Falta permitir a Gravação de Tela.", "Screen Recording is not allowed yet."), button: L("Permitir", "Allow")) {
                    _ = await permissions.request(.screenRecording)
                })
            }
        }
    }

    func stop() async {
        guard !isStopping else { return }
        isStopping = true
        await services.meetingControl.stop()
        isStopping = false
    }

    /// - Returns: `false` when going on needs a new consent.
    func resume() async -> Bool {
        guard !isResuming else { return true }
        isResuming = true
        defer { isResuming = false }
        do {
            return try await MeetingStarter(control: services.meetingControl).resume(meetingID) == .resumed
        } catch {
            notify(.failure(error.localizedDescription))
            return true
        }
    }

    /// After the end, when only the summary is missing.
    func retrySummary() async {
        guard !isResuming else { return }
        isResuming = true
        defer { isResuming = false }
        do {
            try await services.meetingControl.summarize(meetingID: meetingID)
        } catch is CancellationError {
        } catch {
            notify(.failure(error.localizedDescription))
        }
    }

    func openSettings(for permission: PermissionKind) async {
        await services.permissions.openSettings(for: permission)
    }

    func copy(_ text: String) {
        services.system.copyToClipboard(text)
        notify(.done(L("Resposta copiada", "Answer copied")))
    }
}

/// Small changes to a stored meeting. The latest version is read first, because the service writes it too.
nonisolated struct MeetingEdits: Sendable {
    let meetings: any MeetingsRepository

    func rename(_ id: UUID, to title: String) async throws {
        guard var meeting = try await meetings.record(id: id)?.meeting else { return }
        meeting.title = title
        try await meetings.save(meeting)
    }

    func setSummary(_ summary: String, of id: UUID) async throws {
        guard var meeting = try await meetings.record(id: id)?.meeting else { return }
        meeting.summary = summary
        try await meetings.save(meeting)
    }
}
