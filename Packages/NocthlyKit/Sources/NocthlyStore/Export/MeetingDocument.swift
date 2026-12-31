import Foundation
import NocthlyCore

/// The notes and the transcript of a meeting as Markdown files, beside its images.
struct MeetingDocument: Sendable {
    /// In the front matter, so that the folder is recognised under any name. Not the field of a note: the mirror would
    /// take the file for one.
    static let idField = "nocthly_meeting"

    let record: MeetingRecord
    /// The name of each image that is in the folder.
    let images: [UUID: String]
    let userName: String

    static func idLine(_ id: UUID) -> String { "\(idField): \(id.uuidString)" }

    /// The meeting that this is the beginning of the notes of.
    static func id(in text: String) -> String? {
        text.range(of: "\(idField): ").flatMap { UUID(uuidString: String(text[$0.upperBound...].prefix(36))) }?.uuidString
    }

    var notes: String {
        let meeting = record.meeting
        var parts = [heading]
        let summary = Self.harmless(meeting.summary).trimmingCharacters(in: .whitespacesAndNewlines)
        if !summary.isEmpty {
            parts.append(summary)
        } else if !record.insights.isEmpty {
            parts.append(record.insights.map(Self.line).joined(separator: "\n"))
        }
        let images = record.shots.compactMap(image)
        if !images.isEmpty { parts.append("## " + L("Imagens", "Images") + "\n\n" + images.joined(separator: "\n\n")) }
        return parts.joined(separator: "\n\n") + "\n"
    }

    var transcript: String {
        let spoken = record.segments.map { (time: $0.start, text: paragraph($0)) }
        let shown = record.shots.compactMap { shot in image(shot).map { (time: shot.time, text: $0) } }
        // `sorted` keeps the order of equals, so what was said comes before what was shown at the same moment.
        return ([heading] + (spoken + shown).sorted { $0.time < $1.time }.map(\.text)).joined(separator: "\n\n") + "\n"
    }

    // MARK: Pieces

    private var heading: String {
        let meeting = record.meeting
        let start = meeting.startedAt.formatted(.iso8601.year().month().day().timeZone(separator: .omitted).time(includingFractionalSeconds: false))
        var lines = ["---", Self.idLine(meeting.id), "date: \(start)", "---", "", "# " + Self.oneLine(meeting.title)]
        if !meeting.attendees.isEmpty { lines += ["", meeting.attendees.map(Self.oneLine).joined(separator: ", ")] }
        return lines.joined(separator: "\n")
    }

    private func paragraph(_ segment: TranscriptSegment) -> String {
        let me = userName.isEmpty ? L("Você", "You") : userName
        let speaker = segment.speaker ?? (segment.source == .me ? me : L("Outros", "Others"))
        return "**\(Self.oneLine(speaker))** \(Self.clock(segment.start))\n\n\(Self.oneLine(segment.text))"
    }

    private func image(_ shot: MeetingShot) -> String? {
        guard let name = images[shot.id], let link = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return "![\(Self.clock(shot.time))](\(link))"
    }

    private static func line(_ insight: MeetingInsight) -> String {
        let mark = insight.kind == .actionItem ? (insight.isDone ? "- [x] " : "- [ ] ") : "- "
        return mark + oneLine(insight.text) + (insight.owner.map { " (\(oneLine($0)))" } ?? "")
    }

    /// "05:12", or "1:05:12" from the first hour on.
    private static func clock(_ time: TimeInterval) -> String {
        let (hours, minutes, seconds) = parts(of: time)
        return hours > 0 ? "\(hours):\(padded(minutes)):\(padded(seconds))" : "\(padded(minutes)):\(padded(seconds))"
    }

    /// "00h05m12". Names in this form are in the order of the meeting.
    static func imageName(at time: TimeInterval) -> String {
        let (hours, minutes, seconds) = parts(of: time)
        return "\(padded(hours))h\(padded(minutes))m\(padded(seconds))"
    }

    private static func parts(of time: TimeInterval) -> (Int, Int, Int) {
        let total = time.isFinite ? max(0, Int(time)) : 0
        return (total / 3600, total / 60 % 60, total % 60)
    }
    private static func padded(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }

    private static func oneLine(_ text: String) -> String {
        harmless(text.split(whereSeparator: \.isNewline).joined(separator: " "))
    }

    /// Whoever talks or shares in a meeting decides part of this text. An image or a tag in it would make the app that
    /// opens the file fetch an address of theirs.
    private static func harmless(_ text: String) -> String {
        text.replacing("![", with: "!\\[").replacing(/<(?=[A-Za-z\/!?])/, with: "&lt;")
    }
}
