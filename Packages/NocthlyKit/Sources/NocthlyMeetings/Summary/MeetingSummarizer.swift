import Foundation
import NocthlyCore

/// Writes the summary of a meeting of any length.
///
/// A transcript that fits goes in one request. A longer one is condensed part by part, and the summary is written
/// from the condensed notes. When a request fails for a reason that a smaller one could avoid, such as the short
/// context of an on-device model, everything is tried once more in small parts.
struct MeetingSummarizer: Sendable {
    struct Limits: Hashable, Sendable {
        /// Characters of transcript, or of notes, per request.
        var part: Int
        static let standard = Limits(part: 30_000)
        static let small = Limits(part: 6_000)
    }

    /// Requests running at the same time.
    private static let parallelParts = 3

    let text: any TextGenerating

    func summarize(_ record: MeetingRecord, people: MeetingPeople, language: SpokenLanguage) async throws -> String {
        guard !record.segments.isEmpty || !record.shots.isEmpty else { throw MeetingError.nothingToSummarize }
        do {
            return try await summarize(record, people: people, language: language, limits: .standard)
        } catch let error where Self.mayFitSmaller(error) {
            return try await summarize(record, people: people, language: language, limits: .small)
        }
    }

    func summarize(
        _ record: MeetingRecord, people: MeetingPeople, language: SpokenLanguage, limits: Limits
    ) async throws -> String {
        let parts = TranscriptFormatter.chunks(record.segments, limit: limits.part, people: people)
        var material: String
        if parts.count <= 1 {
            material = Untrusted.wrap(TranscriptFormatter.text(record.segments, people: people), as: "transcript")
        } else {
            let transcripts = parts.map { TranscriptFormatter.text($0, people: people) }
            var notes = try await condense(transcripts, as: "transcript", people: people, language: language)
            // Very long meetings: condense the notes again until they fit.
            while notes.count > 1, notes.joined().count > limits.part {
                let grouped = Self.group(notes, limit: limits.part)
                guard grouped.count < notes.count else { break }
                notes = try await condense(grouped, as: "notes", people: people, language: language)
            }
            material = Untrusted.wrap(notes.joined(separator: "\n\n"), as: "notes")
        }
        if let screens = Self.screens(record.shots, limit: limits.part / 6) {
            material += "\n\nText on the shared screen:\n" + Untrusted.wrap(screens, as: "screen")
        }
        if let insights = Self.insights(record.insights, limit: limits.part / 6) {
            material += "\n\nAlready noted during the meeting:\n" + Untrusted.wrap(insights, as: "insights")
        }

        let answer = try await text.generate(
            system: Self.system(people: people, language: language),
            prompt: Self.header(record.meeting) + "\n\n" + material, images: [], purpose: .summary
        )
        let document = SummaryDocument(markdown: answer)
        guard !document.isEmpty else { throw AgentError.invalidResponse("empty summary") }
        return document.markdown(in: language)
    }

    // MARK: Map

    /// Condenses each part, a few at a time, keeping the order.
    private func condense(
        _ parts: [String], as kind: String, people: MeetingPeople, language: SpokenLanguage
    ) async throws -> [String] {
        let system = """
            You condense one part of a meeting so that the whole can be summarised later.
            \(people.promptLines)
            Write short bullet points in \(language.englishName): what was discussed, every decision, every task with its \
            owner and deadline, every number and date, and questions left without an answer. Keep names exactly as written. \
            Do not add anything that is not there and do not write an introduction.

            \(Untrusted.rule)
            """
        return try await withThrowingTaskGroup(of: (Int, String).self) { group in
            var notes = [String](repeating: "", count: parts.count)
            var next = 0
            func addNext() {
                guard next < parts.count else { return }
                let index = next
                next += 1
                let prompt = "Part \(index + 1) of \(parts.count):\n" + Untrusted.wrap(parts[index], as: kind)
                group.addTask {
                    (index, try await text.generate(system: system, prompt: prompt, images: [], purpose: .summary))
                }
            }
            for _ in 0..<Self.parallelParts { addNext() }
            while let (index, note) = try await group.next() {
                notes[index] = note.trimmingCharacters(in: .whitespacesAndNewlines)
                addNext()
            }
            return notes.filter { !$0.isEmpty }
        }
    }

    private static func group(_ notes: [String], limit: Int) -> [String] {
        var groups: [String] = []
        for note in notes {
            if let last = groups.last, last.count + note.count < limit {
                groups[groups.count - 1] = last + "\n\n" + note
            } else {
                groups.append(note)
            }
        }
        return groups
    }

    // MARK: Reduce

    static func system(people: MeetingPeople, language: SpokenLanguage) -> String {
        func heading(_ section: SummaryDocument.Section) -> String { "## " + section.heading(in: language) }
        return """
            You write the summary of a meeting for one of its participants, the user.
            \(people.promptLines)
            Write in \(language.englishName), in Markdown, with exactly these four headings in this order:

            \(heading(.overview))
            Two to five sentences: why people met, what they discussed and how it ended.
            \(heading(.decisions))
            One bullet for each decision.
            \(heading(.actionItems))
            One line for each task: "- [ ] **Owner:** task, with its deadline if one was said". Leave the owner out when \
            nobody took it.
            \(heading(.questions))
            One bullet for each question that was left without an answer.

            Use only what the material says. When a section has nothing, say so in one short sentence. No other headings, \
            no introduction and no closing remarks.

            \(Untrusted.rule)
            """
    }

    static func header(_ meeting: Meeting) -> String {
        var lines = ["Title: \(meeting.title)", "App: \(meeting.appName)"]
        if let end = meeting.endedAt {
            let minutes = Int((end.timeIntervalSince(meeting.startedAt) / 60).rounded())
            lines.append("Length: \(max(1, minutes)) minutes")
        }
        if !meeting.attendees.isEmpty { lines.append("Invited: \(meeting.attendees.prefix(30).joined(separator: ", "))") }
        return "About the meeting:\n" + Untrusted.wrap(lines.joined(separator: "\n"), as: "calendar")
    }

    private static func screens(_ shots: [MeetingShot], limit: Int) -> String? {
        let texts = shots.filter { !$0.recognizedText.isEmpty }
        guard !texts.isEmpty else { return nil }
        let share = max(200, limit / texts.count)
        return String(texts.map { "[\(TranscriptFormatter.timestamp($0.time))] \(SpeechText.tidy($0.recognizedText).prefix(share))" }
            .joined(separator: "\n").prefix(limit))
    }

    private static func insights(_ insights: [MeetingInsight], limit: Int) -> String? {
        let lines = insights.filter { $0.kind != .mention }.map { insight in
            "- \(insight.kind.rawValue): \(insight.text)" + (insight.owner.map { " (owner: \($0))" } ?? "")
        }
        return lines.isEmpty ? nil : String(lines.joined(separator: "\n").prefix(limit))
    }

    /// Errors about the account or the connection fail the same way whatever the size.
    static func mayFitSmaller(_ error: any Error) -> Bool {
        if error is CancellationError || error is MeetingError { return false }
        guard let error = error as? AgentError else { return true }
        return switch error {
        case .invalidResponse, .processFailed: true
        case .missingKey, .unauthorized, .rateLimited, .overloaded, .network, .unavailable: false
        }
    }
}

/// The note a meeting leaves behind.
enum MeetingNote {
    static func body(for meeting: Meeting, language: SpokenLanguage) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language.pick("pt_BR", "en_US", "es_ES"))
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        var details = [formatter.string(from: meeting.startedAt)]
        if let end = meeting.endedAt {
            let minutes = Int((end.timeIntervalSince(meeting.startedAt) / 60).rounded())
            details.append("\(max(1, minutes)) min")
        }
        details.append(meeting.appName)
        var lines = ["# \(SpeechText.tidy(meeting.title))", "", details.filter { !$0.isEmpty }.joined(separator: " · ")]
        if !meeting.attendees.isEmpty {
            lines.append(language.pick("Participantes: ", "Attendees: ", "Participantes: ") + meeting.attendees.joined(separator: ", "))
        }
        return (lines + ["", meeting.summary]).joined(separator: "\n")
    }

    /// Creates the meeting's note, or refreshes the summary inside it. A summary the user edited is left alone.
    static func save(for meeting: Meeting, replacing oldSummary: String, language: SpokenLanguage, in notes: any NotesRepository, now: Date) async throws {
        guard var note = try await notes.notes().first(where: { $0.meetingID == meeting.id }) else {
            let body = body(for: meeting, language: language)
            let note = Note(body: body, createdAt: now, updatedAt: now, meetingID: meeting.id, projectID: meeting.projectID)
            if let notes = notes as? any MeetingNoteCreating { try await notes.create(note) } else { try await notes.save(note) }
            return
        }
        guard !oldSummary.isEmpty, let range = note.body.range(of: oldSummary) else { return }
        note.body.replaceSubrange(range, with: meeting.summary)
        note.updatedAt = now
        try await notes.save(note)
    }
}
