import Foundation
import NocthlyCore

/// The summary as it is read. The stored text does not change.
nonisolated enum SummaryReading {
    /// Leaves out the first heading when it only says "Summary", and the lists of tasks and decisions whose lines are
    /// all beside it already, with their boxes.
    static func text(_ summary: String, beside insights: [MeetingInsight]) -> String {
        var sections: [(heading: String?, lines: [Substring])] = [(nil, [])]
        for line in summary.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("## ") { sections.append((name(of: line), [line])) } else { sections[sections.count - 1].lines.append(line) }
        }
        var isFirst = true
        return sections.compactMap { section -> String? in
            guard let heading = section.heading else { return joined(section.lines) }
            defer { isFirst = false }
            if isFirst, summaryNames.contains(heading) { return joined(section.lines.dropFirst()) }
            if let kind = kinds[heading], isCovered(section.lines.dropFirst(), by: insights.filter { $0.kind == kind }) { return nil }
            return joined(section.lines[...])
        }
        .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private static func joined(_ lines: some Sequence<Substring>) -> String {
        lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func name(of heading: Substring) -> String { fold(heading.dropFirst(3).trimmingCharacters(in: .whitespaces)) }

    private static func isCovered(_ lines: some Sequence<Substring>, by insights: [MeetingInsight]) -> Bool {
        let known = insights.map { words(in: $0.text) }
        return !known.isEmpty && lines.allSatisfy { line in
            let said = words(in: line)
            return said.isEmpty || known.contains { Double($0.intersection(said).count) >= Double($0.count) * 0.6 }
        }
    }

    /// The words that carry the meaning.
    private static func words(in text: some StringProtocol) -> Set<String> {
        Set(fold(text).split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 3 || $0.allSatisfy(\.isNumber) }.map(String.init))
    }

    private static func fold(_ text: some StringProtocol) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Folded, in the languages the service writes.
    private static let summaryNames: Set<String> = ["resumo", "summary"]
    private static let kinds: [String: MeetingInsight.Kind] = [
        "decisoes": .decision, "decisions": .decision, "tarefas": .actionItem, "action items": .actionItem,
        "proximos passos": .actionItem, "next steps": .actionItem,
    ]
}
