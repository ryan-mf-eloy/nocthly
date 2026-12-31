import Foundation
import NocthlyCore

/// A meeting as a Markdown document, to paste anywhere.
nonisolated enum MeetingMarkdown {
    static func document(_ record: MeetingRecord, clock: MeetingsClock) -> String {
        let meeting = record.meeting
        var parts = ["# " + oneLine(MeetingText.title(of: meeting)), oneLine(MeetingText.details(of: meeting, clock: clock))]
        let summary = meeting.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !summary.isEmpty { parts.append(summary) }
        if let insights = insights(record.insights) { parts.append("## Insights\n\n" + insights) }
        if !record.segments.isEmpty { parts.append("## " + L("Transcrição", "Transcript") + "\n\n" + transcript(record.segments)) }
        return parts.joined(separator: "\n\n") + "\n"
    }

    static func transcript(_ segments: [TranscriptSegment]) -> String {
        var turns: [String] = []
        for row in TranscriptRow.build(segments: segments, shots: []) {
            guard case .speech(let segment) = row.content else { continue }
            let text = oneLine(segment.text)
            if row.startsTurn || turns.isEmpty {
                turns.append("**\(TranscriptSpeaker(segment).title)** (\(MeetingText.stamp(segment.start)))\n\(text)")
            } else {
                turns[turns.count - 1] += " " + text
            }
        }
        return turns.joined(separator: "\n\n")
    }

    static func insights(_ insights: [MeetingInsight]) -> String? {
        let groups = InsightGroup.build(insights)
        guard !groups.isEmpty else { return nil }
        return groups.map { group in
            "### \(group.title)\n" + group.insights.map(line).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private static func line(_ insight: MeetingInsight) -> String {
        let marker = insight.kind == .actionItem ? (insight.isDone ? "- [x] " : "- [ ] ") : "- "
        let context = [insight.owner, MeetingText.stamp(insight.time)].compactMap(\.self).filter { !$0.isEmpty }
        var line = marker + oneLine(insight.text) + " (\(context.joined(separator: ", ")))"
        if insight.kind == .mention, let answer = insight.detail, !answer.isEmpty { line += "\n  " + oneLine(answer) }
        return line
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Insights of one kind, in the order the screen shows them.
nonisolated struct InsightGroup: Hashable, Identifiable, Sendable {
    var kind: MeetingInsight.Kind
    var insights: [MeetingInsight]
    var id: MeetingInsight.Kind { kind }

    static let order: [MeetingInsight.Kind] = [.actionItem, .decision, .question, .fact, .mention]

    static func build(_ insights: [MeetingInsight]) -> [InsightGroup] {
        order.compactMap { kind in
            let matching = insights.filter { $0.kind == kind && !$0.isDismissed }.sorted { $0.time < $1.time }
            return matching.isEmpty ? nil : InsightGroup(kind: kind, insights: matching)
        }
    }

    var title: String {
        switch kind {
        case .actionItem: L("Tarefas", "Action items")
        case .decision: L("Decisões", "Decisions")
        case .question: L("Perguntas em aberto", "Open questions")
        case .fact: L("Fatos", "Facts")
        case .mention: L("Quando chamaram você", "When your name came up")
        }
    }
}

nonisolated extension MeetingInsight {
    /// Put aside by the person. A task that is done stays, with its tick; a call that was answered stays too.
    var isDismissed: Bool {
        switch kind {
        case .decision, .question, .fact: isDone
        case .actionItem, .mention: false
        }
    }
}
