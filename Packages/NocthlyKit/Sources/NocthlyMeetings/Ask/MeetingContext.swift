import Foundation
import NocthlyCore

/// The parts of a meeting that matter for one question, small enough for one request.
struct MeetingContext: Hashable, Sendable {
    /// Blocks of recorded text. Untrusted.
    var blocks: [String] = []
    /// Images whose text matches the question, best first.
    var shots: [MeetingShot] = []
    /// Moments that match the question, in order.
    var moments: [TimeInterval] = []

    struct Limits: Hashable, Sendable {
        var transcript = 14_000
        var screen = 3_000
        var insights = 3_000
        var images = 3
        init() {}
    }

    /// - Parameter elapsed: seconds since the start while the meeting is running; `nil` for a past one.
    init(
        for question: String, about record: MeetingRecord, people: MeetingPeople,
        elapsed: TimeInterval?, limits: Limits = Limits()
    ) {
        let segments = record.segments.sorted { $0.start < $1.start }
        let query = ContentWords(question)
        let ranked = Self.rank(segments.map(\.text), for: query)
        moments = ranked.prefix(3).map { segments[$0].start }.sorted()

        var facts = ["Title: \(record.meeting.title)", "App: \(record.meeting.appName)"]
        facts.append("Started: \(record.meeting.startedAt.formatted(.iso8601))")
        if let elapsed { facts.append("Still running, now at \(TranscriptFormatter.timestamp(elapsed))") }
        if !record.meeting.attendees.isEmpty { facts.append("Invited: \(record.meeting.attendees.prefix(30).joined(separator: ", "))") }
        blocks.append("Meeting\n" + facts.joined(separator: "\n"))

        if !record.meeting.summary.isEmpty { blocks.append("Summary\n" + record.meeting.summary.prefix(limits.insights)) }
        let notes = record.insights.suffix(80).map { insight in
            "[\(TranscriptFormatter.timestamp(insight.time))] \(insight.kind.rawValue): \(insight.text)"
                + (insight.owner.map { " (owner: \($0))" } ?? "")
        }
        if !notes.isEmpty { blocks.append("Insights\n" + notes.joined(separator: "\n").prefix(limits.insights)) }

        let excerpt = Self.excerpt(of: segments, ranked: ranked, question: question, elapsed: elapsed, limit: limits.transcript, people: people)
        if !excerpt.isEmpty { blocks.append("Transcript\n" + excerpt) }

        let shotRanking = Self.rank(record.shots.map(\.recognizedText), for: query)
        let asksAboutScreen = Self.mentionsScreen(question)
        // "What was on the screen?" wants the latest image even when no word matches.
        let chosen = shotRanking + (asksAboutScreen ? record.shots.indices.reversed().filter { !shotRanking.contains($0) } : [])
        shots = chosen.prefix(limits.images).map { record.shots[$0] }
        let screenTexts = chosen.map { record.shots[$0] }.filter { !$0.recognizedText.isEmpty }
            .map { "[\(TranscriptFormatter.timestamp($0.time))] \(SpeechText.tidy($0.recognizedText).prefix(800))" }
        if !screenTexts.isEmpty { blocks.append("Text on the shared screen\n" + screenTexts.joined(separator: "\n").prefix(limits.screen)) }
    }

    // MARK: Retrieval

    /// Indices of the texts that share words with the query, best first (BM25).
    static func rank(_ texts: [String], for query: ContentWords) -> [Int] {
        let terms = query.stems.union(query.numbers)
        guard !terms.isEmpty, !texts.isEmpty else { return [] }
        let documents = texts.map(termCounts)
        let lengths = documents.map { Double($0.values.reduce(0, +)) }
        let average = max(1, lengths.reduce(0, +) / Double(lengths.count))
        var scores = [Double](repeating: 0, count: texts.count)
        for term in terms {
            let holders = documents.indices.filter { documents[$0][term] != nil }
            guard !holders.isEmpty else { continue }
            let with = Double(holders.count) + 0.5
            let without = Double(texts.count - holders.count) + 0.5
            let rarity: Double = log(1 + without / with)
            for index in holders {
                let count = Double(documents[index][term] ?? 0)
                let relativeLength: Double = lengths[index] / average
                let saturation: Double = count + 0.3 + 0.9 * relativeLength
                scores[index] += rarity * (2.2 * count / saturation)
            }
        }
        let matching = scores.indices.filter { scores[$0] > 0 }
        return matching.sorted { scores[$0] == scores[$1] ? $0 < $1 : scores[$0] > scores[$1] }
    }

    private static func termCounts(_ text: String) -> [String: Int] {
        var counts: [String: Int] = [:]
        for word in SpeechText.words(in: text) where !ContentWords.stopWords.contains(word.folded) {
            let isNumber = word.folded.first?.isNumber == true
            counts[isNumber ? word.folded : ContentWords.stem(word.folded), default: 0] += 1
        }
        return counts
    }

    /// The whole transcript when it fits; otherwise the best passages with their neighbours, in order.
    private static func excerpt(
        of segments: [TranscriptSegment], ranked: [Int], question: String, elapsed: TimeInterval?, limit: Int, people: MeetingPeople
    ) -> String {
        let lines = segments.map { TranscriptFormatter.line($0, people: people) }
        if lines.reduce(0, { $0 + $1.count + 1 }) <= limit { return lines.joined(separator: "\n") }

        var chosen: Set<Int> = []
        var size = 0
        /// `false` when it does not fit.
        @discardableResult
        func take(_ index: Int, upTo limit: Int) -> Bool {
            guard segments.indices.contains(index), !chosen.contains(index) else { return true }
            guard size + lines[index].count < limit else { return false }
            chosen.insert(index)
            size += lines[index].count + 1
            return true
        }

        let end = segments.map(\.end).max() ?? 0
        let period = TimeReference.period(in: question, end: elapsed ?? end)
        if let period {
            for index in segments.indices where segments[index].end >= period.lowerBound && segments[index].start <= period.upperBound {
                take(index, upTo: limit * 3 / 4)
            }
        }
        // While it runs, "what did they mean?" is about what was just said.
        let recentLimit = size + limit / (elapsed == nil ? 8 : 4)
        for index in segments.indices.reversed() { if !take(index, upTo: recentLimit) { break } }
        for index in ranked where size < limit {
            for neighbour in [index, index + 1, index - 1] { take(neighbour, upTo: limit) }
        }
        // A broad question matches nothing in particular: sample the whole meeting.
        if ranked.isEmpty, period == nil {
            let total = lines.reduce(0) { $0 + $1.count }
            let step = total / max(1, limit - size) + 1
            for index in stride(from: 0, to: segments.count, by: step) { take(index, upTo: limit) }
        }

        var result: [String] = []
        var previous = -1
        for index in chosen.sorted() {
            if index != previous + 1 { result.append("[…]") }
            result.append(lines[index])
            previous = index
        }
        if previous != segments.count - 1 { result.append("[…]") }
        return result.joined(separator: "\n")
    }

    private static func mentionsScreen(_ question: String) -> Bool {
        let words = Set(SpeechText.words(in: question).map(\.folded))
        return !words.isDisjoint(with: [
            "tela", "telas", "slide", "slides", "imagem", "imagens", "grafico", "print", "apresentacao", "mostrou", "mostraram",
            "screen", "image", "images", "chart", "graph", "screenshot", "deck", "shown", "showed",
        ])
    }
}

/// "nos últimos 5 minutos", "aos 12:30", "minute 40".
enum TimeReference {
    static func period(in question: String, end: TimeInterval) -> ClosedRange<TimeInterval>? {
        let text = SpeechText.fold(question)
        if let match = text.firstMatch(of: /(?:ultim[oa]s?|last|past)\s+(\d{1,3})\s*min/), let minutes = Double(match.output.1) {
            return max(0, end - minutes * 60)...max(0, end)
        }
        if text.contains(/agora ha pouco|acab(?:ou|aram) de|ultimo minuto|just (?:said|now|asked)|last minute|right now/) {
            return max(0, end - 120)...max(0, end)
        }
        var moment = text.firstMatch(of: /\d{1,2}:\d{2}(?::\d{2})?/).flatMap { TranscriptFormatter.seconds(from: String($0.output)) }
        if moment == nil, let match = text.firstMatch(of: /(?:minuto|minute)s?\s+(\d{1,3})/) {
            moment = Double(match.output.1).map { $0 * 60 }
        }
        guard let moment, moment <= end + 60 else { return nil }
        return max(0, moment - 60)...(moment + 120)
    }
}
