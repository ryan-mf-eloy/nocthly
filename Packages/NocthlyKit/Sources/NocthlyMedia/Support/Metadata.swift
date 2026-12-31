import Foundation

/// What an app or a web page says about what it plays. Anybody can write anything there, so it is made fit to show once,
/// where it comes in.
enum Metadata {
    /// One line of a sane length, without the characters that nobody sees and that turn the text around them.
    static func line(_ text: String) -> String {
        var line = String.UnicodeScalarView()
        for scalar in text.unicodeScalars.prefix(2_000) {
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: line.append(" ")
            case .format where !joiners.contains(scalar): continue
            default: line.append(scalar)
            }
        }
        return String(String(line).trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
    }

    /// Persian and some languages of India need them inside words, an emoji is often several ones joined, and flags of
    /// regions are written with tags.
    private static let joiners = CharacterSet(charactersIn: "\u{200C}\u{200D}").union(CharacterSet(charactersIn: "\u{E0020}"..."\u{E007F}"))

    /// A live stream has no end, or one that is days away.
    static func length(_ seconds: TimeInterval?) -> TimeInterval? { seconds.flatMap { $0 > 0 && $0 < 7 * 86_400 ? $0 : nil } }
}
