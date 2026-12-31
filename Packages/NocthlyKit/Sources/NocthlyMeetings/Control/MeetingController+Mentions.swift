import Foundation
import NocthlyCore

extension MeetingController {
    private static let checkDeadline: Duration = .seconds(8)
    private static let answerDeadline: Duration = .seconds(60)

    func listenForMentions(_ event: TranscriptEvent, in session: MeetingSession) {
        guard event.source == .others, settings().meetings.answersWhenCalled else { return }
        updatePeople(in: session)
        guard session.mentions != nil else { return }
        session.mentions?.hear(event)
        checkMentions(session)
    }

    /// Checks one candidate at a time; words that arrive meanwhile make the next one.
    private func checkMentions(_ session: MeetingSession) {
        guard session.mentionCheck == nil else { return }
        session.mentionCheck = Task {
            while !Task.isCancelled, session.isRunning, let candidate = session.mentions?.nextCandidate() {
                let verdict = await judge(candidate, in: session)
                guard !Task.isCancelled, session.isRunning else { break }
                let insightID = UUID()
                let outcome = session.mentions?.resolve(candidate, with: verdict, now: elapsed(session), insightID: insightID)
                act(on: outcome ?? .none, about: candidate, insightID: insightID, in: session)
            }
            session.mentionCheck = nil
        }
    }

    /// Asks the quick model. When it cannot answer in time, the name together with a question is enough.
    private func judge(_ candidate: MentionCandidate, in session: MeetingSession) async -> MentionVerdict {
        let context = session.assembler.recent(30, before: candidate.time)
        let system = MentionPrompt.system(people: session.people)
        let prompt = MentionPrompt.prompt(for: candidate, context: context, people: session.people)
        let answer = try? await withDeadline(Self.checkDeadline, clock: clock) { [text] in
            try await text.generate(system: system, prompt: prompt, images: [], purpose: .quick)
        }
        return answer.flatMap(MentionPrompt.verdict(from:)) ?? session.mentions?.heuristicVerdict(for: candidate) ?? .notCalled
    }

    private func act(on outcome: MentionOutcome, about candidate: MentionCandidate, insightID: UUID, in session: MeetingSession) {
        switch outcome {
        case .none: break
        case .wait(let interval):
            session.mentionWait?.cancel()
            session.mentionWait = Task {
                try? await clock.sleep(for: .seconds(interval))
                guard !Task.isCancelled, session.isRunning else { return }
                let insightID = UUID()
                let outcome = session.mentions?.stopWaiting(for: candidate, now: elapsed(session), insightID: insightID)
                act(on: outcome ?? .none, about: candidate, insightID: insightID, in: session)
            }
        case .notify(let question, let repeats):
            notify(question: question, repeats: repeats, about: candidate, insightID: insightID, in: session)
        }
    }

    private func notify(question: String, repeats: UUID?, about candidate: MentionCandidate, insightID: UUID, in session: MeetingSession) {
        // The same question again: show the answer that is already there.
        if let repeats, let known = session.record.insights.first(where: { $0.id == repeats }) {
            mentionBroadcaster.send(MeetingMention(meetingID: session.id, question: known.text, insight: known))
            if known.detail == nil, session.answers[known.id] == nil { suggestAnswer(to: known, in: session) }
            return
        }
        let insight = MeetingInsight(id: insightID, kind: .mention, text: question, time: candidate.time)
        session.record.insights.append(insight)
        publish(session)
        mentionBroadcaster.send(MeetingMention(meetingID: session.id, question: question, insight: insight))
        save(insight, of: session)
        suggestAnswer(to: insight, in: session)
    }

    private func suggestAnswer(to insight: MeetingInsight, in session: MeetingSession) {
        session.unanswered.remove(insight.id)
        session.answers[insight.id] = Task {
            let answer = await answer(to: insight, in: session)
            // The person may have dismissed the call while the answer was being written.
            await flushSaves(session)
            await readEdits(of: session)
            guard !Task.isCancelled, session.isRunning else { return }
            session.answers[insight.id] = nil
            guard let index = session.record.insights.firstIndex(where: { $0.id == insight.id }) else { return }
            guard let answer else {
                session.unanswered.insert(insight.id)
                publish(session)
                announce(session.record.insights[index], isUnanswered: true, in: session)
                return
            }
            session.record.insights[index].detail = answer.text
            session.record.insights[index].sources = answer.sources
            let answered = session.record.insights[index]
            publish(session)
            announce(answered, isUnanswered: false, in: session)
            save(answered, of: session)
        }
    }

    /// The meeting went to another project: what is being written read the one it left.
    func answerAgain(in session: MeetingSession) {
        for (id, task) in session.answers {
            task.cancel()
            session.answers[id] = nil
            if let insight = session.record.insights.first(where: { $0.id == id }) { suggestAnswer(to: insight, in: session) }
        }
    }

    /// Whoever dismissed the call is not disturbed again about it.
    private func announce(_ insight: MeetingInsight, isUnanswered: Bool, in session: MeetingSession) {
        guard !insight.isDone else { return }
        mentionBroadcaster.send(MeetingMention(meetingID: session.id, question: insight.text, insight: insight, isUnanswered: isUnanswered))
    }

    /// Notes, past meetings and connections through the agent; the transcript alone when the agent cannot run.
    private func answer(to insight: MeetingInsight, in session: MeetingSession) async -> MeetingAnswer? {
        let request = MentionAnswer.request(
            question: insight.text, meeting: session.record.meeting, transcript: session.assembler.recent(180, before: insight.time),
            screen: session.record.shots.last { $0.time >= insight.time - 300 }?.recognizedText,
            people: session.people, language: language(of: session)
        )
        func usable(_ answer: MeetingAnswer?) -> MeetingAnswer? {
            guard let text = answer?.text.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return MeetingAnswer(text: text, sources: answer?.sources ?? [])
        }
        let answered = try? await withDeadline(Self.answerDeadline, clock: clock) { [answerer] in
            try await answerer(request) { _ in }
        }
        if let answer = usable(answered) { return answer }
        guard !Task.isCancelled else { return nil }
        let written = try? await withDeadline(Self.answerDeadline, clock: clock) { [text] in
            try await text.generate(
                system: "You help a person during a live meeting.\n\n" + Untrusted.rule, prompt: request.plainPrompt,
                images: [], purpose: .meetingAnswer
            )
        }
        return usable(written.map { MeetingAnswer(text: $0) })
    }
}
