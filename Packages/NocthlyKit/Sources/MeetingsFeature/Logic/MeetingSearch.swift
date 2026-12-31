import Foundation
import NocthlyCore

/// Finding words in titles and transcripts, without minding case and accents.
nonisolated enum SearchHighlight {
    static func words(of query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Every word of the query is somewhere in the text.
    static func matches(_ query: String, in text: String) -> Bool {
        let words = words(of: query)
        return !words.isEmpty && words.allSatisfy { text.range(of: $0, options: options) != nil }
    }

    /// Where the words are, in order and without overlaps.
    static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for word in Set(words(of: query)) {
            var start = text.startIndex
            while let range = text.range(of: word, options: options, range: start..<text.endIndex), !range.isEmpty {
                found.append(range)
                start = range.upperBound
            }
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { merged, range in
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
    }

    /// The part of a long text around the first match, cut between words.
    static func snippet(of text: String, around query: String, before: Int = 36, length: Int = 150) -> String {
        guard text.count > length else { return text }
        let first = ranges(of: query, in: text).first?.lowerBound ?? text.startIndex
        var start = text.index(first, offsetBy: -before, limitedBy: text.startIndex) ?? text.startIndex
        if start > text.startIndex, let space = text[start..<first].firstIndex(where: \.isWhitespace) { start = text.index(after: space) }
        var end = text.index(start, offsetBy: length, limitedBy: text.endIndex) ?? text.endIndex
        if end < text.endIndex, let space = text[first..<end].lastIndex(where: \.isWhitespace), space > first { end = space }
        return (start > text.startIndex ? "…" : "") + text[start..<end] + (end < text.endIndex ? "…" : "")
    }

    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
}

/// One meeting that answers a search, with the moments where it was said.
nonisolated struct MeetingSearchResult: Hashable, Identifiable, Sendable {
    var meeting: Meeting
    var moments: [TranscriptSegment]
    /// Moments that did not fit.
    var hiddenCount: Int
    var id: UUID { meeting.id }

    static let momentLimit = 3

    /// Titles first, then transcripts, each in the order received.
    static func merge(
        query: String, meetings: [Meeting], hits: [(meeting: Meeting, segment: TranscriptSegment)]
    ) -> [MeetingSearchResult] {
        var order: [UUID] = []
        var found: [UUID: (meeting: Meeting, segments: [TranscriptSegment])] = [:]
        for meeting in meetings where SearchHighlight.matches(query, in: meeting.title) {
            order.append(meeting.id)
            found[meeting.id] = (meeting, [])
        }
        for hit in hits {
            if found[hit.meeting.id] == nil {
                order.append(hit.meeting.id)
                found[hit.meeting.id] = (hit.meeting, [])
            }
            found[hit.meeting.id]?.segments.append(hit.segment)
        }
        return order.compactMap { id in
            found[id].map { entry in
                MeetingSearchResult(
                    meeting: entry.meeting, moments: Array(entry.segments.prefix(momentLimit)),
                    hiddenCount: max(0, entry.segments.count - momentLimit)
                )
            }
        }
    }
}
