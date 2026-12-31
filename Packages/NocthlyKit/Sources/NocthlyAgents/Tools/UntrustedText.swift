import Foundation
import NocthlyCore

/// Marks text that came from outside, such as a transcript, a tool result or the screen, so the model can tell it
/// apart from what the person asked. The system prompt explains the markers. The real protection is the approval
/// every `write` action goes through.
public enum UntrustedText {
    private static let tag = "untrusted_content"

    public static func wrap(_ text: String, source: String) -> String {
        "<\(tag) source=\"\(attribute(source))\">\n\(disarmed(text))\n</\(tag)>"
    }

    /// The same result with its text wrapped. Images cannot carry markers and stay as they are.
    public static func wrap(_ result: ToolResult, source: String) -> ToolResult {
        var result = result
        result.content = result.content.map { item in
            if case .image = item { return item }
            let text = item.plainText
            return text.isEmpty ? item : .text(wrap(text, source: source))
        }
        return result
    }

    /// The start of a text that may hold wrapped parts, without leaving the last one open: what comes after it would
    /// read as untrusted too.
    static func prefix(_ text: String, _ limit: Int) -> String {
        let start = String(text.prefix(limit))
        let isOpen = start.components(separatedBy: "<\(tag) ").count > start.components(separatedBy: "</\(tag)>").count
        return isOpen ? start + "\n</\(tag)>" : start
    }

    /// A text that closes the marker by itself could pretend that what follows is trusted.
    private static func disarmed(_ text: String) -> String {
        text.replacingOccurrences(of: tag, with: "untrusted-content", options: .caseInsensitive)
    }

    private static func attribute(_ source: String) -> String {
        let allowed = source.map { $0 == "\"" || $0 == "<" || $0 == ">" || $0.isNewline ? " " : $0 }
        return disarmed(String(allowed))
    }
}
