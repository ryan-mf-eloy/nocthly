import Foundation
import NocthlyCore

/// What an extraction changes in the meeting.
struct InsightChanges: Hashable, Sendable {
    var added: [MeetingInsight] = []
    /// Existing insights that learned something, such as who is responsible.
    var updated: [MeetingInsight] = []
    var isEmpty: Bool { added.isEmpty && updated.isEmpty }
}

/// Finds decisions, action items, open questions and facts in a stretch of transcript.
struct InsightExtractor: Sendable {
    /// The model answered something that is not the requested JSON.
    struct UnreadableAnswer: Error {}

    /// Characters of transcript per request.
    static let chunkSize = 9_000
    /// Transcript before the new part, so that sentences are not read out of context.
    private static let contextLength = 1_200
    private static let similarityLimit = 0.6

    let text: any TextGenerating

    func extract(
        from segments: [TranscriptSegment], after previous: [TranscriptSegment], existing: [MeetingInsight],
        people: MeetingPeople, language: SpokenLanguage
    ) async throws -> InsightChanges {
        guard !segments.isEmpty else { return InsightChanges() }
        let answer = try await text.generate(
            system: Self.system(people: people, language: language),
            prompt: Self.prompt(segments: segments, after: previous, existing: existing, people: people),
            images: [], purpose: .summary
        )
        guard let found = Self.parse(answer, segments: segments, people: people) else { throw UnreadableAnswer() }
        return Self.merge(found, into: existing)
    }

    // MARK: Prompt

    static func system(people: MeetingPeople, language: SpokenLanguage) -> String {
        """
        You take notes in a live meeting. From the new part of the transcript, extract only what is worth remembering:
        - decision: something the group settled.
        - action_item: a task somebody took on or was given, starting with a verb. owner is who does it, or null.
        - question: something asked that nobody answered.
        - fact: a number, date or piece of information that people will need later. At most two.
        \(people.promptLines)
        Write each text in \(language.englishName), in one sentence of at most 20 words that is clear on its own. \
        Never invent anything and never repeat an insight from the list of known ones, not even in other words. \
        An empty list is a good answer.

        \(Untrusted.rule)

        Answer with this JSON and nothing else:
        {"insights": [{"kind": "action_item", "text": "...", "owner": "Name or null", "time": "mm:ss"}]}
        """
    }

    static func prompt(
        segments: [TranscriptSegment], after previous: [TranscriptSegment], existing: [MeetingInsight], people: MeetingPeople
    ) -> String {
        var context: [TranscriptSegment] = []
        var length = 0
        for segment in previous.reversed() {
            length += segment.text.count
            if length > contextLength { break }
            context.insert(segment, at: 0)
        }
        let known = existing.suffix(60).map { insight in
            "- \(Kind(insight.kind).rawValue): \(insight.text)" + (insight.owner.map { " (\($0))" } ?? "")
        }
        var parts: [String] = []
        if !known.isEmpty { parts.append("Known insights:\n" + Untrusted.wrap(known.joined(separator: "\n"), as: "insights")) }
        if !context.isEmpty {
            parts.append("Before it, already analysed:\n" + Untrusted.wrap(TranscriptFormatter.text(context, people: people), as: "transcript"))
        }
        parts.append("New part:\n" + Untrusted.wrap(TranscriptFormatter.text(segments, people: people), as: "transcript"))
        return parts.joined(separator: "\n\n")
    }

    // MARK: Answer

    private enum Kind: String {
        case decision, question, fact, mention
        case actionItem = "action_item"

        init(_ kind: MeetingInsight.Kind) {
            self = switch kind {
            case .decision: .decision
            case .actionItem: .actionItem
            case .question: .question
            case .fact: .fact
            case .mention: .mention
            }
        }

        /// Models translate and shorten the names they were given.
        static func insight(named name: String) -> MeetingInsight.Kind? {
            let name = SpeechText.fold(name).filter(\.isLetter)
            if name.hasPrefix("decis") { return .decision }
            if name.hasPrefix("action") || name.hasPrefix("task") || name.hasPrefix("tarefa") || name.hasPrefix("todo") { return .actionItem }
            if name.hasPrefix("question") || name.hasPrefix("openquestion") || name.hasPrefix("pergunta") { return .question }
            if name.hasPrefix("fact") || name.hasPrefix("fato") { return .fact }
            return nil
        }
    }

    /// `nil` when there is no JSON at all; unusable entries are skipped.
    static func parse(_ answer: String, segments: [TranscriptSegment], people: MeetingPeople) -> [MeetingInsight]? {
        let entries: [JSONValue]
        switch LenientJSON.value(in: answer) {
        case .array(let list)?: entries = list
        case .object(let object)?:
            if let list = object["insights"]?.arrayValue { entries = list }
            else if object["kind"] != nil { entries = LenientJSON.objects(in: answer) }
            else if let list = object.values.compactMap(\.arrayValue).first { entries = list }
            else { return nil }
        default:
            // Cut off by the output limit: keep the complete entries.
            entries = LenientJSON.objects(in: answer)
            if entries.isEmpty { return nil }
        }
        return entries.compactMap { insight(from: $0, segments: segments, people: people) }
    }

    private static func insight(from entry: JSONValue, segments: [TranscriptSegment], people: MeetingPeople) -> MeetingInsight? {
        guard let kind = (entry["kind"] ?? entry["type"])?.stringValue.flatMap(Kind.insight(named:)) else { return nil }
        var text = SpeechText.tidy(entry["text"]?.stringValue ?? "")
        while let first = text.first, "-*•".contains(first) { text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces) }
        guard text.count >= 4, !ContentWords(text).isEmpty else { return nil }
        return MeetingInsight(
            kind: kind, text: CallHeuristic.shortened(text, limit: 240),
            owner: kind == .actionItem ? owner(entry["owner"]?.stringValue, people: people) : nil,
            time: time(of: entry["time"], text: text, in: segments)
        )
    }

    static func owner(_ name: String?, people: MeetingPeople) -> String? {
        guard let name = name.map(SpeechText.tidy), name.count > 1, name.count <= 60 else { return nil }
        let folded = SpeechText.fold(name)
        let nobody: Set<String> = [
            "null", "none", "nil", "n/a", "unknown", "unassigned", "nobody", "undefined", "not defined", "not specified",
            "nenhum", "ninguem", "indefinido", "nao definido", "a definir", "desconhecido", "tbd", "participant", "participante",
        ]
        if nobody.contains(folded) { return nil }
        let isUser = ["user", "the user", "me", "eu", "you", "voce"].contains(folded) || folded.hasSuffix("(user)")
            || (!people.userName.isEmpty && folded == SpeechText.fold(people.userName))
        if isUser { return people.userName.isEmpty ? L("Você", "You") : people.userName }
        return name
    }

    /// The model's time when it falls inside the transcript it read, otherwise the paragraph that says the same.
    private static func time(of value: JSONValue?, text: String, in segments: [TranscriptSegment]) -> TimeInterval {
        let start = segments.first?.start ?? 0
        let end = segments.map(\.end).max() ?? start
        let said = value?.doubleValue ?? value?.stringValue.flatMap(TranscriptFormatter.seconds(from:))
        if let said, said >= start - 1, said <= end + 1 { return min(max(said, start), end) }
        let words = ContentWords(text)
        let best = segments.map { (time: $0.start, score: words.coverage(by: ContentWords($0.text))) }.max { $0.score < $1.score }
        return best.flatMap { $0.score > 0 ? $0.time : nil } ?? end
    }

    // MARK: Merge

    static func merge(_ found: [MeetingInsight], into existing: [MeetingInsight]) -> InsightChanges {
        var changes = InsightChanges()
        var known = existing.map { (insight: $0, words: ContentWords($0.text)) }
        for insight in found {
            let words = ContentWords(insight.text)
            guard let index = known.firstIndex(where: { isSame(insight, words, $0.insight, $0.words) }) else {
                changes.added.append(insight)
                known.append((insight, words))
                continue
            }
            guard known[index].insight.kind == .actionItem, known[index].insight.owner == nil, let owner = insight.owner else { continue }
            known[index].insight.owner = owner
            let updated = known[index].insight
            if let position = changes.added.firstIndex(where: { $0.id == updated.id }) {
                changes.added[position] = updated
            } else {
                changes.updated.append(updated)
            }
        }
        return changes
    }

    private static func isSame(
        _ new: MeetingInsight, _ newWords: ContentWords, _ old: MeetingInsight, _ oldWords: ContentWords
    ) -> Bool {
        let similarity = newWords.similarity(to: oldWords)
        if new.kind == old.kind { return similarity >= similarityLimit }
        // A question put to the user is already there as a mention.
        if new.kind == .question, old.kind == .mention { return similarity >= similarityLimit }
        return new.kind == .fact && similarity >= 0.8
    }
}
