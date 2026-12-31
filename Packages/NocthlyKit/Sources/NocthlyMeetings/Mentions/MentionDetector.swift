import Foundation
import NocthlyCore

/// Something said to, or about, the user that deserves a closer look.
struct MentionCandidate: Hashable, Sendable {
    var id = UUID()
    /// Changes when more words arrive, so a stale verdict is not applied.
    var revision = 0
    /// How the recogniser wrote the name.
    var heard: String
    /// When the name was said, in seconds since the meeting started.
    var time: TimeInterval
    var end: TimeInterval
    var speaker: String?
    /// The utterance with the name and what the others said right after it.
    var text: String
    /// The name was only in a volatile result, so words alone are not proof.
    var needsModel: Bool
}

enum MentionVerdict: Hashable, Sendable {
    case notCalled
    /// Called, but the question is still to come.
    case waiting
    case asked(String)
}

enum MentionOutcome: Hashable, Sendable {
    case none
    /// Ask again when more is said, and give up waiting after the interval.
    case wait(TimeInterval)
    /// - Parameter repeats: the insight that already holds this question.
    case notify(question: String, repeats: UUID?)
}

/// Notices when the user is called: a cheap filter on every result, then a question for the model (or, without
/// one, `CallHeuristic`), then a cool-down. Holds the state; the controller makes the calls.
struct MentionDetector: Sendable {
    /// At least this long between warnings about the same subject.
    static let coolDown: TimeInterval = 20
    /// The same question later than this is a new one.
    static let memory: TimeInterval = 300
    /// Words this soon after the name still belong to the call.
    static let followUp: TimeInterval = 10
    static let waitForQuestion: TimeInterval = 6
    private static let maximumChecks = 4

    private struct Notice: Sendable {
        var question: String
        var subject: ContentWords
        var time: TimeInterval
        var insightID: UUID
    }

    private let people: MeetingPeople
    private let names: NameMatcher
    private var candidate: MentionCandidate?
    private var needsCheck = false
    private var notices: [Notice] = []
    private var volatileHit: String?

    /// `nil` when no name is registered: the feature is off.
    init?(people: MeetingPeople) {
        guard let names = NameMatcher(people: people) else { return nil }
        self.people = people
        self.names = names
    }

    /// The same detector for other people, keeping what was already noticed. `false` when there is no name any more.
    mutating func update(people: MeetingPeople) -> Bool {
        guard var next = MentionDetector(people: people) else { return false }
        next.notices = notices
        next.candidate = candidate
        next.needsCheck = needsCheck
        self = next
        return true
    }

    // MARK: Filter

    /// Feeds what the others said.
    mutating func hear(_ event: TranscriptEvent) {
        guard event.source == .others else { return }
        guard event.isFinal else {
            // The last word may still be growing: "Raian" becomes "Raiane".
            let words = SpeechText.words(in: event.text)
            let complete = names.matches(in: words).filter { $0.words.upperBound < words.count }
            if let hit = complete.last { volatileHit = hit.heard }
            return
        }
        defer { volatileHit = nil }
        let text = SpeechText.tidy(event.text)
        guard !text.isEmpty else { return }

        if let match = names.matches(in: text).first {
            // A name right after an unanswered call is the same person insisting.
            if var open = candidate, isFollowUp(event, of: open), open.revision + 1 < Self.maximumChecks {
                open.needsModel = false
                extend(open, with: text, event)
            } else {
                begin(heard: match.heard, text: text, event, needsModel: false)
            }
        } else if let open = candidate, isFollowUp(event, of: open) {
            extend(open, with: text, event)
        } else if let volatileHit {
            begin(heard: volatileHit, text: text, event, needsModel: true)
        }
    }

    private mutating func begin(heard: String, text: String, _ event: TranscriptEvent, needsModel: Bool) {
        candidate = MentionCandidate(
            heard: heard, time: event.start, end: event.end, speaker: event.speaker, text: text, needsModel: needsModel
        )
        needsCheck = true
    }

    private mutating func extend(_ open: MentionCandidate, with text: String, _ event: TranscriptEvent) {
        var open = open
        guard open.revision + 1 < Self.maximumChecks else {
            candidate = nil
            needsCheck = false
            return
        }
        open.text += " " + text
        open.end = max(open.end, event.end)
        open.revision += 1
        candidate = open
        needsCheck = true
    }

    private func isFollowUp(_ event: TranscriptEvent, of open: MentionCandidate) -> Bool {
        event.start - open.end <= Self.followUp && (event.speaker == open.speaker || event.speaker == nil || open.speaker == nil)
    }

    // MARK: Decision

    /// The candidate waiting for a verdict. Each version is handed out once.
    mutating func nextCandidate() -> MentionCandidate? {
        guard needsCheck else { return nil }
        needsCheck = false
        return candidate
    }

    func heuristicVerdict(for candidate: MentionCandidate) -> MentionVerdict {
        guard !candidate.needsModel, let question = CallHeuristic.question(in: candidate.text, names: names) else { return .notCalled }
        return .asked(question)
    }

    /// - Parameter insightID: identifies the notice if this question turns out to be new.
    mutating func resolve(
        _ checked: MentionCandidate, with verdict: MentionVerdict, now: TimeInterval, insightID: UUID
    ) -> MentionOutcome {
        guard let open = candidate, open.id == checked.id else { return .none }
        // When more was said while the model was thinking, that version is checked next.
        switch verdict {
        case .notCalled:
            return .none
        case .waiting:
            return open.revision == checked.revision ? .wait(Self.waitForQuestion) : .none
        case .asked(let question):
            candidate = nil
            needsCheck = false
            return notice(question, now: now, insightID: insightID)
        }
    }

    /// The question never came: being called is reason enough to warn.
    mutating func stopWaiting(for waiting: MentionCandidate, now: TimeInterval, insightID: UUID) -> MentionOutcome {
        guard let open = candidate, open.id == waiting.id, open.revision == waiting.revision else { return .none }
        candidate = nil
        return notice(CallHeuristic.shortened(open.text), now: now, insightID: insightID)
    }

    private mutating func notice(_ question: String, now: TimeInterval, insightID: UUID) -> MentionOutcome {
        notices.removeAll { now - $0.time > Self.memory }
        let subject = subject(of: question)
        if let index = notices.lastIndex(where: { isSame($0.subject, subject, elapsed: now - $0.time) }) {
            guard now - notices[index].time >= Self.coolDown else { return .none }
            notices[index].time = now
            return .notify(question: notices[index].question, repeats: notices[index].insightID)
        }
        notices.append(Notice(question: question, subject: subject, time: now, insightID: insightID))
        return .notify(question: question, repeats: nil)
    }

    /// What a question is about, without the user's name in it.
    private func subject(of question: String) -> ContentWords {
        let words = SpeechText.words(in: question)
        let named = Set(names.matches(in: words).flatMap { Array($0.words) })
        return ContentWords(words.indices.filter { !named.contains($0) }.map { String(words[$0].raw) }.joined(separator: " "))
    }

    private func isSame(_ first: ContentWords, _ second: ContentWords, elapsed: TimeInterval) -> Bool {
        // "Ryan? Are you there?" right after a question is the same call.
        if first.isEmpty || second.isEmpty { return elapsed < Self.coolDown || (first.isEmpty && second.isEmpty) }
        return first.similarity(to: second) >= 0.5 || max(first.coverage(by: second), second.coverage(by: first)) >= 0.75
    }
}

// MARK: - Model

/// Asks the quick model whether the user was called.
enum MentionPrompt {
    static func system(people: MeetingPeople) -> String {
        """
        You follow a live meeting for one person, the user, and decide one thing: is somebody speaking to the user \
        right now and expecting an answer?
        \(people.promptLines)
        Speech recognition may misspell the user's name. A different name, even a similar one, is a different person.

        called is true when the user is addressed: asked a question, asked to do or explain something, or given the floor.
        called is false when people talk about the user, thank or greet the user without asking anything, or ask \
        somebody else.
        question is what the user must answer, in one short sentence, in the language of the meeting, complete enough \
        to be understood alone. Use null when the user was called but the question has not been said yet.

        \(Untrusted.rule)

        Answer with this JSON and nothing else: {"called": true, "question": "..."}
        """
    }

    static func prompt(for candidate: MentionCandidate, context: [TranscriptSegment], people: MeetingPeople) -> String {
        """
        The last seconds of the meeting:
        \(Untrusted.wrap(TranscriptFormatter.text(context, people: people), as: "transcript"))

        The moment to judge, where the user's name was heard as "\(candidate.heard)":
        \(Untrusted.wrap("[\(TranscriptFormatter.timestamp(candidate.time))] \(candidate.text)", as: "transcript"))
        """
    }

    /// `nil` when the model did not follow the format.
    static func verdict(from answer: String) -> MentionVerdict? {
        guard let value = LenientJSON.value(in: answer), let called = bool(value["called"]) else { return nil }
        guard called else { return .notCalled }
        let question = SpeechText.tidy(value["question"]?.stringValue ?? "")
        if question.isEmpty || ["null", "none", "n/a"].contains(question.lowercased()) { return .waiting }
        return .asked(CallHeuristic.shortened(question))
    }

    private static func bool(_ value: JSONValue?) -> Bool? {
        if let flag = value?.boolValue { return flag }
        return switch value?.stringValue?.lowercased() {
        case "true", "yes", "sim": true
        case "false", "no", "não", "nao": false
        default: nil
        }
    }
}
