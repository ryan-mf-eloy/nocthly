import Foundation
import NocthlyCore

/// Who is in the meeting, for prompts and for telling the user apart from people with similar names.
struct MeetingPeople: Hashable, Sendable {
    var userName: String
    var aliases: [String]
    var attendees: [String]

    init(userName: String, aliases: [String] = [], attendees: [String] = []) {
        self.userName = SpeechText.tidy(userName)
        self.aliases = aliases.map(SpeechText.tidy).filter { !$0.isEmpty }
        self.attendees = attendees.map(SpeechText.tidy).filter { !$0.isEmpty }
    }

    init(settings: AppSettings, attendees: [String]) {
        self.init(userName: settings.general.userName, aliases: settings.general.userAliases, attendees: attendees)
    }

    /// How transcripts name the user.
    var userLabel: String { userName.isEmpty ? "User" : userName }

    var userLines: String {
        var lines = ["The user is \(userName.isEmpty ? "the person labelled \"User\"" : "\"\(userName)\"")."]
        if !aliases.isEmpty { lines.append("The user is also called: \(aliases.joined(separator: ", ")).") }
        return lines.joined(separator: "\n")
    }

    /// Only for prompts that carry `Untrusted.rule`: whoever sends the invitation chooses how the guests are called.
    var promptLines: String {
        guard !attendees.isEmpty else { return userLines }
        return userLines + "\nInvited:\n" + Untrusted.wrap(attendees.prefix(30).joined(separator: ", "), as: "calendar")
    }
}

enum TranscriptFormatter {
    /// "12:34", or "1:02:34" from the first hour on.
    static func timestamp(_ time: TimeInterval) -> String {
        let total = time.isFinite ? max(0, Int(time)) : 0
        let (hours, minutes, seconds) = (total / 3600, total / 60 % 60, total % 60)
        func padded(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return hours > 0 ? "\(hours):\(padded(minutes)):\(padded(seconds))" : "\(padded(minutes)):\(padded(seconds))"
    }

    /// Reads "12:34", "1:02:34", "[12:34]" or a number of seconds.
    static func seconds(from text: String) -> TimeInterval? {
        guard let match = text.firstMatch(of: /(?:(\d{1,2}):)?(\d{1,3}):([0-5]\d)/) else {
            return Double(text.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        }
        let hours = match.output.1.flatMap { Double($0) } ?? 0
        guard let minutes = Double(match.output.2), let seconds = Double(match.output.3) else { return nil }
        return hours * 3600 + minutes * 60 + seconds
    }

    static func line(_ segment: TranscriptSegment, people: MeetingPeople) -> String {
        let speaker = switch segment.source {
        case .me: people.userLabel + " (user)"
        case .others: segment.speaker ?? "Participant"
        }
        return "[\(timestamp(segment.start))] \(speaker): \(segment.text)"
    }

    static func text(_ segments: some Sequence<TranscriptSegment>, people: MeetingPeople) -> String {
        segments.map { line($0, people: people) }.joined(separator: "\n")
    }

    /// Splits a transcript into parts of at most `limit` characters, without breaking a paragraph.
    static func chunks(_ segments: [TranscriptSegment], limit: Int, people: MeetingPeople) -> [[TranscriptSegment]] {
        var chunks: [[TranscriptSegment]] = []
        var size = 0
        for segment in segments {
            let length = line(segment, people: people).count + 1
            if chunks.isEmpty || size + length > limit {
                chunks.append([])
                size = 0
            }
            chunks[chunks.count - 1].append(segment)
            size += length
        }
        return chunks
    }
}
