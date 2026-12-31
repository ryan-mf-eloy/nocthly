import Foundation
import NocthlyCore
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
            case unavailable(String)
        }

        var insight: MeetingInsight
        var answer: Answer
    }

    /// What the right side is about: whatever came last.
    enum Focus: Hashable {
        case call(Call)
        case exchange(AskModel.Exchange)

        var id: UUID {
            switch self {
            case .call(let call): call.insight.id
            case .exchange(let exchange): exchange.id
            }
        }
    }

    let meetingID: UUID
    private(set) var meeting: Meeting
    private(set) var status: LiveMeeting.Status
    private(set) var rows: [TranscriptRow] = []
    /// Who spoke, for the colours of their faces.
    private(set) var voices: [String] = []
    private(set) var drafts: [Draft] = []
    /// The same, for what goes on in a line that is already there, by the id of that line.
    private(set) var endings: [UUID: String] = [:]
    private(set) var snapshots: LiveMeeting.Snapshots
    private(set) var warning: MeetingWarning?
    private(set) var nextLanguage: LiveMeeting.NextLanguage?
    /// Bundle id of the app of the call, and the mark of its service.
    private(set) var app: String?
    private(set) var service: String?
    /// Grows whenever something is added at the end of the transcript.
    private(set) var tail = 0
    private(set) var isTakingShot = false
    private(set) var isStopping = false
    private(set) var isResuming = false
    private(set) var destination: TranscriptDestination?
    /// The answers that are not the current one, in place of it.
    var showsHistory = false
    /// Calls that will not get an answer, by insight.
    private var unanswered: Set<UUID> = []

    let levels = LevelsModel()
    let insights: InsightsModel
    let ask: AskModel
    let shots: ShotsModel
    @ObservationIgnored private var segments: [TranscriptSegment] = []
    @ObservationIgnored private var storedShots: [MeetingShot] = []
    /// When the last call to the person arrived here.
    @ObservationIgnored private var calledAt = Date.distantPast
    @ObservationIgnored private var lastCall: UUID?
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let notify: (Notice) -> Void

    init(_ live: LiveMeeting, services: AppServices, desk: MeetingsDesk, notify: @escaping (Notice) -> Void) {
        meetingID = live.record.meeting.id
        meeting = live.record.meeting
        status = live.status
        snapshots = live.snapshots
        self.services = services
        self.notify = notify
        insights = InsightsModel(meetingID: live.record.meeting.id, services: services, desk: desk, notify: notify)
        ask = desk.ask(about: live.record.meeting.id, control: services.meetingControl)
        shots = ShotsModel(meetingID: live.record.meeting.id, services: services, desk: desk, notify: notify)
        receive(live)
        // What was there before did not arrive now: a question asked after it is still the latest.
        calledAt = insights.calls.first.map { live.record.meeting.startedAt.addingTimeInterval($0.time) } ?? .distantPast
        shots.onChange = { [weak self] in self?.arrange() }
    }

    /// The answers it suggests follow at once.
    func move(to project: UUID?) async {
        guard meeting.projectID != project else { return }
        meeting.projectID = project
        await services.meetingControl.setProject(project)
    }

    /// The name and the people come with it.
    func link(to event: CalendarEvent?) async { await services.meetingControl.link(to: event) }

    // MARK: Stream

    func receive(_ live: LiveMeeting) {
        guard live.record.meeting.id == meetingID else { return }
        if live.record.meeting != meeting { meeting = live.record.meeting }
        if live.status != status { status = live.status }
        if live.warning != warning { warning = live.warning }
        if live.nextLanguage != nextLanguage { nextLanguage = live.nextLanguage }
        if live.unanswered != unanswered { unanswered = live.unanswered }
        if live.snapshots != snapshots { snapshots = live.snapshots }
        if live.app != app { app = live.app }
        let service = CallService.id(of: live)
        if service != self.service { self.service = service }
        levels.receive(live.levels)
        insights.receive(live.record.insights)
        if let latest = insights.calls.first?.id, latest != lastCall {
            lastCall = latest
            calledAt = Date()
        }

        var grew = false
        if live.record.segments != segments || live.record.shots != storedShots {
            segments = live.record.segments
            storedShots = live.record.shots
            shots.receive(storedShots)
            arrange()
            grew = true
        }
        let endings = Self.endings(live.volatile, of: live.continued, in: rows)
        if endings != self.endings {
            self.endings = endings
            grew = true
        }
        let started = live.volatile.filter { source, _ in live.continued[source].map { endings[$0] == nil } ?? true }
        let drafts = Self.drafts(started, after: rows.last { $0.speaker != nil })
        if drafts != self.drafts {
            self.drafts = drafts
            grew = true
        }
        if grew { tail += 1 }
    }

    private func arrange() {
        rows = TranscriptRow.build(segments: segments, shots: shots.all)
        let voices = TranscriptRow.voices(in: rows)
        if voices != self.voices { self.voices = voices }
    }

    /// Where they stay when they become final, so that nothing moves then.
    nonisolated static func endings(
        _ volatile: [AudioSource: String], of continued: [AudioSource: UUID], in rows: [TranscriptRow]
    ) -> [UUID: String] {
        var endings: [UUID: String] = [:]
        for (source, id) in continued {
            guard let text = volatile[source]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
                  rows.contains(where: { $0.id == id })
            else { continue }
            endings[id] = text
        }
        return endings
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
        if unanswered.contains(insight.id) { return Call(insight: insight, answer: .unavailable(MeetingText.noAnswer)) }
        return Call(insight: insight, answer: isRunning ? .searching : .unavailable(L("A reunião acabou antes da resposta.", "The meeting ended before the answer.")))
    }

    var focus: Focus? {
        guard let exchange = ask.latest else { return call.map(Focus.call) }
        guard let call, calledAt > exchange.askedAt else { return .exchange(exchange) }
        return .call(call)
    }

    var history: [AnswerItem] {
        AnswerItem.history(calls: insights.calls, exchanges: ask.exchanges, of: meeting, leavingOut: focus?.id)
    }

    /// Tasks, decisions and open questions as they are found, the latest first.
    var found: [MeetingInsight] { insights.found([.actionItem, .decision, .question]).sorted { $0.time > $1.time } }

    // MARK: Actions

    func go(to time: TimeInterval) {
        guard let row = TranscriptRow.row(at: time, in: rows) else { return }
        destination = TranscriptDestination(row.id, after: destination)
    }

    /// Puts away what is on the right side and the calls before it. The history keeps them.
    func dismissFocus() async {
        if case .exchange = focus { ask.close() }
        for call in insights.calls where !call.isDone { await insights.setDone(true, for: call.id) }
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
            if await services.permissions.status(of: .screenRecording) == .granted {
                notify(.failure(error.localizedDescription))
            } else {
                notify(.missing(L("Falta permitir a Gravação de Tela", "Screen Recording is not allowed yet"), button: L("Permitir", "Allow")) { [weak self, services] in
                    if await services.permissionCenter.ask(.screenRecording) { await self?.takeShot() }
                })
            }
        }
    }

    /// The automatic images, for this meeting only. The others were not told about them when they were off.
    func setSnapshots(_ isOn: Bool) async {
        let wasOff = snapshots == .off
        await services.meetingControl.setSnapshots(isOn)
        guard isOn, wasOff else { return }
        notify(.next(
            L("Avise que agora ficam imagens", "Tell the others that images are kept now"), symbol: "bubble.left", button: L("Copiar aviso", "Copy notice")
        ) { [services] in services.system.copyToClipboard(MeetingDisclosure.imagesNotice) })
    }

    func allowSnapshots() async {
        await services.permissionCenter.ask(.screenRecording)
        await setSnapshots(true)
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

    func copy(_ text: String) { services.system.copyToClipboard(text) }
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
