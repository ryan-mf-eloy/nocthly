import Foundation
import NocthlyCore
import NocthlyDesign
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
    private(set) var folder: URL?
    /// The note written from this meeting.
    private(set) var noteID: UUID?
    var tab = Tab.summary
    /// The summary while it is being edited.
    var draft = ""
    private(set) var isEditing = false
    private(set) var isSummarizing = false
    private(set) var summaryProblem: String?

    // Transcript search
    var query = "" { didSet { if query != oldValue { findMatches() } } }
    private(set) var matches: [UUID] = []
    private(set) var currentMatch: Int?
    private(set) var destination: TranscriptDestination?

    let insights: InsightsModel
    let ask: AskModel
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let desk: MeetingsDesk
    @ObservationIgnored private let notify: (NToastItem) -> Void

    init(meetingID: UUID, services: AppServices, desk: MeetingsDesk, notify: @escaping (NToastItem) -> Void) {
        self.meetingID = meetingID
        self.services = services
        self.desk = desk
        self.notify = notify
        insights = InsightsModel(meetingID: meetingID, services: services, desk: desk, notify: notify)
        ask = desk.ask(about: meetingID, control: services.meetingControl)
    }

    var meeting: Meeting? { record?.meeting }
    var hasSummary: Bool { meeting?.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
    var length: TimeInterval? {
        guard let record else { return nil }
        let end = record.meeting.endedAt.map { $0.timeIntervalSince(record.meeting.startedAt) } ?? 0
        return max(end, record.segments.last?.end ?? 0)
    }

    // MARK: Loading

    /// Loads and keeps up with changes until cancelled.
    func follow() async {
        await load()
        for await _ in services.meetings.changes() { await load() }
    }

    func followNotes() async {
        await findNote()
        for await _ in services.notes.changes() { await findNote() }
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
                rows = TranscriptRow.build(segments: record.segments, shots: record.shots)
                if !record.shots.isEmpty, folder == nil { folder = try? services.meetings.folder(for: meetingID) }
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

    func beginEditing() {
        draft = record?.meeting.summary ?? ""
        isEditing = true
    }

    var hasUnsavedEdits: Bool { isEditing && draft != record?.meeting.summary }

    func cancelEditing() { isEditing = false }

    func saveDraft() async {
        guard isEditing else { return }
        if hasUnsavedEdits {
            guard await saveSummary(draft) else { return }
        }
        isEditing = false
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
            notify(NToastItem(L("Resumo refeito", "Summary rewritten"), symbol: "sparkles", duration: 8) { [weak self] in
                Task { _ = await self?.saveSummary(old) }
            })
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
        record.insights = insights.all
        services.system.copyToClipboard(MeetingMarkdown.document(record, clock: clock))
        notify(.done(L("Reunião copiada em Markdown", "Meeting copied as Markdown")))
    }

    private func report(_ error: any Error) {
        notify(.failure(error.localizedDescription))
    }
}
