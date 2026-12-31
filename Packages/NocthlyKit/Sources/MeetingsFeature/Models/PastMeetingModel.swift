import Foundation
import NocthlyCore
import Observation

/// One finished meeting.
@Observable
final class PastMeetingModel {
    enum Phase: Hashable {
        case loading, loaded
        /// Deleted, or never existed.
        case missing
        case failed(String)
    }

    enum Tab: Hashable { case summary, transcript, images }

    let meetingID: UUID
    private(set) var phase = Phase.loading
    private(set) var record: MeetingRecord?
    private(set) var rows: [TranscriptRow] = []
    /// Who spoke, for the colours of their faces.
    private(set) var voices: [String] = []
    /// The note written from this meeting.
    private(set) var noteID: UUID?
    var tab = Tab.summary
    /// The summary while it is being edited.
    var draft = ""
    private(set) var isEditing = false
    /// The answers that are not the current one, in place of what came out of the meeting.
    var showsHistory = false
    private(set) var isSummarizing = false
    private(set) var summaryProblem: String?

    // Transcript search
    var query = "" { didSet { if query != oldValue { findMatches() } } }
    private(set) var matches: [UUID] = []
    private(set) var currentMatch: Int?
    private(set) var destination: TranscriptDestination?

    let insights: InsightsModel
    let ask: AskModel
    let shots: ShotsModel
    /// The summary as it was before editing.
    @ObservationIgnored private var original = ""
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let desk: MeetingsDesk
    @ObservationIgnored private let notify: (Notice) -> Void

    init(meetingID: UUID, services: AppServices, desk: MeetingsDesk, notify: @escaping (Notice) -> Void) {
        self.meetingID = meetingID
        self.services = services
        self.desk = desk
        self.notify = notify
        insights = InsightsModel(meetingID: meetingID, services: services, desk: desk, notify: notify)
        ask = desk.ask(about: meetingID, control: services.meetingControl)
        shots = ShotsModel(meetingID: meetingID, services: services, desk: desk, notify: notify)
        shots.onChange = { [weak self] in self?.arrange() }
    }

    var meeting: Meeting? { record?.meeting }
    /// Who was there: the invitation or, without one, the voices that had a name.
    var people: [String] { record.map { MeetingDigest($0).people } ?? [] }
    /// What the reading shows, next to the tasks and decisions.
    var reading: String { SummaryReading.text(meeting?.summary ?? "", beside: insights.found([.actionItem, .decision])) }
    var history: [AnswerItem] {
        guard let meeting else { return [] }
        return AnswerItem.history(calls: insights.calls, exchanges: ask.exchanges, of: meeting, leavingOut: ask.latest?.id)
    }
    var hasSummary: Bool { meeting?.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
    var length: TimeInterval? {
        guard let record else { return nil }
        let end = record.meeting.endedAt.map { $0.timeIntervalSince(record.meeting.startedAt) } ?? 0
        return max(end, record.segments.last?.end ?? 0)
    }

    // MARK: Loading

    /// Loads and keeps up with changes until cancelled.
    func follow() async {
        // Before the first reading, or what changes during it would be missed.
        let changes = services.meetings.changes()
        await load()
        for await _ in changes { await load() }
    }

    func followNotes() async {
        let changes = services.notes.changes()
        await findNote()
        for await _ in changes { await findNote() }
    }

    func load() async {
        do {
            guard let record = try await services.meetings.record(id: meetingID) else {
                if phase != .missing { phase = .missing }
                return
            }
            show(record)
        } catch {
            // What is on screen is still right.
            if record == nil { phase = .failed(error.localizedDescription) }
        }
    }

    private func show(_ record: MeetingRecord) {
        if record != self.record {
            let isSameTranscript = record.segments == self.record?.segments && record.shots == self.record?.shots
            self.record = record
            insights.receive(record.insights)
            if !isSameTranscript {
                shots.receive(record.shots)
                arrange()
                if !query.isEmpty { findMatches() }
            }
        }
        guard phase != .loaded else { return }
        phase = .loaded
        if !hasSummary, !rows.isEmpty { tab = .transcript }
        if let target = desk.takeTarget(for: meetingID) {
            query = target.query
            go(to: target.time)
        }
    }

    private func arrange() {
        rows = TranscriptRow.build(segments: record?.segments ?? [], shots: shots.all)
        voices = TranscriptRow.voices(in: rows)
        if shots.all.isEmpty, tab == .images { tab = .summary }
    }

    private func findNote() async {
        let notes = try? await services.notes.notes()
        let id = notes?.first { $0.meetingID == meetingID }?.id
        if id != noteID { noteID = id }
    }

    // MARK: Transcript

    func go(to time: TimeInterval) {
        guard let row = TranscriptRow.row(at: time, in: rows) else { return }
        if let index = matches.firstIndex(of: row.id) { currentMatch = index }
        tab = .transcript
        aim(at: row.id)
    }

    func moveMatch(by step: Int) {
        guard !matches.isEmpty else { return }
        let next = ((currentMatch ?? (step > 0 ? -1 : 0)) + step + matches.count) % matches.count
        currentMatch = next
        aim(at: matches[next])
    }

    private func findMatches() {
        matches = rows.filter { row in
            if case .speech(let segment) = row.content { SearchHighlight.matches(query, in: segment.text) } else { false }
        }.map(\.id)
        currentMatch = matches.isEmpty ? nil : 0
        if let first = matches.first { aim(at: first) }
    }

    private func aim(at rowID: UUID) {
        destination = TranscriptDestination(rowID, after: destination)
    }

    // MARK: Editing

    func rename(_ title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let old = record?.meeting.title, title != old else { return }
        record?.meeting.title = title
        do {
            try await MeetingEdits(meetings: services.meetings).rename(meetingID, to: title)
        } catch {
            record?.meeting.title = old
            report(error)
        }
    }

    func link(to event: CalendarEvent?) async {
        do { try await services.meetings.link(meetingID, to: event) } catch { report(error) }
    }

    func beginEditing() {
        original = record?.meeting.summary ?? ""
        draft = original
        tab = .summary
        isEditing = true
    }

    /// Saves what is written so far. Called while the person writes.
    func saveDraft() async {
        guard isEditing, draft != record?.meeting.summary else { return }
        _ = await saveSummary(draft)
    }

    /// Saves and goes back to reading. The text from before can still be brought back.
    func finishEditing() async {
        guard isEditing else { return }
        await saveDraft()
        guard draft == record?.meeting.summary else { return }
        isEditing = false
        let original = original
        guard draft != original else { return }
        notify(.undoable(L("Resumo salvo", "Summary saved"), symbol: "checkmark", undo: { [weak self] in
            Task { _ = await self?.saveSummary(original) }
        }))
    }

    /// Writes the summary again. The previous text can be brought back.
    func summarize() async {
        guard !isSummarizing else { return }
        let old = record?.meeting.summary ?? ""
        isSummarizing = true
        summaryProblem = nil
        defer { isSummarizing = false }
        do {
            try await services.meetingControl.summarize(meetingID: meetingID)
            await load()
            guard !old.isEmpty, record?.meeting.summary != old else { return }
            notify(.undoable(L("Resumo refeito", "Summary rewritten"), symbol: "sparkles", undo: { [weak self] in
                Task { _ = await self?.saveSummary(old) }
            }))
        } catch is CancellationError {
        } catch {
            summaryProblem = error.localizedDescription
        }
    }

    func dismissSummaryProblem() { summaryProblem = nil }

    private func saveSummary(_ summary: String) async -> Bool {
        do {
            try await MeetingEdits(meetings: services.meetings).setSummary(summary, of: meetingID)
            record?.meeting.summary = summary
            return true
        } catch {
            report(error)
            return false
        }
    }

    // MARK: Taking it elsewhere

    func copySummary() {
        guard let summary = record?.meeting.summary, hasSummary else { return }
        services.system.copyToClipboard(summary)
        notify(.done(L("Resumo copiado", "Summary copied")))
    }

    func copyDocument(clock: MeetingsClock) {
        guard var record else { return }
        record.insights = insights.all.filter { !desk.dismissedInsights.contains($0.id) }
        services.system.copyToClipboard(MeetingMarkdown.document(record, clock: clock))
        notify(.done(L("Reunião copiada em Markdown", "Meeting copied as Markdown")))
    }

    func copy(_ text: String) { services.system.copyToClipboard(text) }

    private func report(_ error: any Error) {
        notify(.failure(error.localizedDescription))
    }
}
