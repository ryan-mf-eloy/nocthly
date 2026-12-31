import Foundation

/// Turns the minutes an answer cites, such as [12:34], into links that move the transcript.
///
/// The links go to an address that can never exist, so nothing opens if one escapes.
nonisolated enum MinuteCitations {
    private static let host = "minute.nocthly.invalid"

    static func url(for time: TimeInterval) -> URL? {
        URL(string: "https://\(host)/\(max(0, Int(time)))")
    }

    static func time(in url: URL) -> TimeInterval? {
        guard url.host() == host else { return nil }
        return Int(url.lastPathComponent).map(TimeInterval.init)
    }

    /// One or more minutes in brackets.
    private static var list: Regex<(Substring, Substring)> {
        /\[\s*((?:\d{1,2}:)?\d{1,3}:[0-5]\d(?:\s*(?:[,;–—-]|e|and|a|to)\s*(?:\d{1,2}:)?\d{1,3}:[0-5]\d)*)\s*\](?!\()/
    }

    /// The answer without the minutes in brackets, and the minutes.
    static func takingOut(of answer: String) -> (text: String, minutes: [TimeInterval]) {
        var minutes: [TimeInterval] = []
        let text = answer.replacing(list) { match in
            for stamp in match.output.1.matches(of: /(?:\d{1,2}:)?\d{1,3}:[0-5]\d/) {
                if let time = MeetingText.seconds(from: stamp.output), !minutes.contains(time) { minutes.append(time) }
            }
            return ""
        }
        return (text.replacing(/\ +([.,;:!?]|$)/) { $0.output.1 }, minutes)
    }

    /// - Parameter duration: length of the meeting. Times without brackets only count when the answer has none in
    ///   brackets and they fall inside it, because "14:30" may as well be a time of day.
    static func linked(_ answer: String, duration: TimeInterval?) -> String {
        if answer.firstMatch(of: list) != nil {
            return answer.replacing(list) { linkTimes(in: String($0.output.1)) }
        }
        guard let duration else { return answer }
        return answer.replacing(/(^|[^\d:\[\/.,])((?:\d{1,2}:)?\d{1,2}:[0-5]\d)(?![\d:\]])/) { match in
            guard let time = MeetingText.seconds(from: match.output.2), time <= duration, let url = url(for: time) else {
                return String(match.output.0)
            }
            return "\(match.output.1)[\(match.output.2)](\(url.absoluteString))"
        }
    }

    private static func linkTimes(in list: String) -> String {
        list.replacing(/(?:\d{1,2}:)?\d{1,3}:[0-5]\d/) { match in
            guard let time = MeetingText.seconds(from: match.output), let url = url(for: time) else { return String(match.output) }
            return "[\(match.output)](\(url.absoluteString))"
        }
    }
}
