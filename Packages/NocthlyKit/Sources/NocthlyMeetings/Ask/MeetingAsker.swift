import Foundation
import NocthlyCore

/// Answers questions about one meeting, always pointing to the minute.
struct MeetingAsker: Sendable {
    /// Larger images are refused by some providers.
    private static let maximumImageSize = 4_500_000

    let text: any TextGenerating
    let answerer: MeetingAnswerer

    func answer(
        _ question: String, about record: MeetingRecord, people: MeetingPeople,
        elapsed: TimeInterval?, folder: URL?, onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        guard !record.segments.isEmpty || !record.shots.isEmpty else {
            return L("Ainda não há nada transcrito nesta reunião.", "Nothing has been transcribed in this meeting yet.")
        }
        let context = MeetingContext(for: question, about: record, people: people, elapsed: elapsed)
        let request = MeetingAnswerRequest(
            meetingID: record.meeting.id, prompt: Self.prompt(question, people: people, isRunning: elapsed != nil),
            context: context.blocks, images: images(context.shots, in: folder), projectID: record.meeting.projectID
        )
        let progress = MutexBox("")
        do {
            let answer = try await answerer(request) { partial in
                progress.withLock { $0 = partial }
                onPartial(partial)
            }
            let written = answer.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !written.isEmpty else { throw AgentError.invalidResponse("empty answer") }
            return Self.finished(written, sources: answer.sources, moments: context.moments)
        } catch {
            // Cancelled, or the person already read part of an answer that cannot be replaced by another.
            if Task.isCancelled || error is CancellationError || !progress.withLock({ $0 }).isEmpty { throw error }
            return try await answerWithoutConnections(request, moments: context.moments, onPartial: onPartial)
        }
    }

    /// The transcript alone still answers most questions when the agent cannot run.
    private func answerWithoutConnections(
        _ request: MeetingAnswerRequest, moments: [TimeInterval], onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        var written = ""
        let stream = text.streamText(
            system: "You are a meeting assistant.\n\n" + Untrusted.rule, prompt: request.plainPrompt,
            images: request.images, purpose: .meetingAnswer
        )
        for try await partial in stream {
            written = partial
            onPartial(partial)
        }
        try Task.checkCancellation()
        written = written.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !written.isEmpty else { throw AgentError.invalidResponse("empty answer") }
        return Self.finished(written, sources: [], moments: moments)
    }

    private static func prompt(_ question: String, people: MeetingPeople, isRunning: Bool) -> String {
        """
        \(question)

        How to answer:
        - The question is about the meeting in the context\(isRunning ? ", which is still running" : ""). Use its \
        transcript, insights and images first, and the read-only tools only when the meeting is not enough.
        - Cite the minute of everything taken from the meeting, as [12:34].
        - When the answer is not there, say so. Never guess.
        - Be brief and answer in the language of the question.
        \(people.userLines)
        """
    }

    /// Adds what the model left out: the minutes and the sources outside the meeting.
    static func finished(_ answer: String, sources: [String], moments: [TimeInterval]) -> String {
        var answer = answer
        if !moments.isEmpty, answer.firstMatch(of: /\d{1,3}:[0-5]\d/) == nil {
            let list = moments.map { "[\(TranscriptFormatter.timestamp($0))]" }.joined(separator: " ")
            answer += "\n\n" + L("Trechos relacionados: ", "Related moments: ") + list
        }
        let missing = sources.filter { !$0.isEmpty && !answer.contains($0) }
        if !missing.isEmpty { answer += "\n\n" + L("Fontes: ", "Sources: ") + missing.joined(separator: ", ") }
        return answer
    }

    private func images(_ shots: [MeetingShot], in folder: URL?) -> [ImageAttachment] {
        guard let folder else { return [] }
        return shots.compactMap { shot in
            // The name comes from the database: never let it leave the folder.
            let name = URL(fileURLWithPath: shot.fileName).lastPathComponent
            guard let data = try? Data(contentsOf: folder.appending(path: name)), !data.isEmpty,
                  data.count <= Self.maximumImageSize else { return nil }
            return ImageAttachment(data: data, mimeType: name.lowercased().hasSuffix(".png") ? "image/png" : "image/jpeg")
        }
    }
}

/// The suggested answer when the user is called.
enum MentionAnswer {
    static func request(
        question: String, meeting: Meeting, transcript: [TranscriptSegment], screen: String?,
        people: MeetingPeople, language: SpokenLanguage
    ) -> MeetingAnswerRequest {
        let shown = SpeechText.tidy(screen ?? "").prefix(1_500)
        return MeetingAnswerRequest(
            meetingID: meeting.id,
            prompt: """
                Somebody in a live meeting just asked the user the question under "Question" in the context. Write what the \
                user can say right now.
                - Look it up with the read-only tools: notes, past meetings and connected services. The transcript shows what \
                it is about.
                - At most three short sentences in \(language.englishName), in the first person, ready to be spoken. No \
                greeting, no Markdown.
                - State only what you found. If you found nothing, suggest an honest reply that promises to check.
                \(people.userLines)
                """,
            context: [
                "Question\n" + question,
                "Meeting\nTitle: \(meeting.title)\nInvited: \(meeting.attendees.prefix(30).joined(separator: ", "))",
                "Transcript of the last minutes\n" + TranscriptFormatter.text(transcript, people: people),
            ] + (shown.isEmpty ? [] : ["Text on the shared screen\n" + shown]),
            projectID: meeting.projectID
        )
    }
}
