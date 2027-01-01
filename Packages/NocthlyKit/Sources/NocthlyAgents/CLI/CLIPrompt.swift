import Foundation
import NocthlyCore

/// One user turn for a command-line app.
///
/// These apps keep the conversation themselves. When there is a session, only what it has not seen is sent; when
/// there is none, the earlier conversation goes along as text.
struct CLIPrompt: Hashable, Sendable {
    var text: String
    var images: [ImageAttachment]

    static let historyLimit = 120_000
    private static let shortestEntry = 1_000
    static let toolResultLimit = 2_000
    static let imageLimit = 8

    /// - Parameter resuming: the backend whose own session is being continued.
    init(_ messages: [ChatMessage], resuming backend: BackendID?) {
        var unseen = messages[...]
        if let backend {
            let lastSeen = messages.lastIndex { message in
                message.role == .assistant && (message.model == nil || message.model?.backend == backend)
            }
            if let lastSeen { unseen = messages[(lastSeen + 1)...] }
            // Tool results of the app's own calls are already in its session.
            unseen = unseen.drop { $0.role == .tool }
            if unseen.isEmpty { unseen = messages.suffix(1) }
        }
        let lastUser = unseen.lastIndex { $0.role == .user } ?? unseen.endIndex
        let current = unseen[lastUser...].filter { $0.role == .user }
        let earlier = unseen[..<lastUser]

        let request = current.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n")
        text = [Self.transcript(earlier), request].filter { !$0.isEmpty }.joined(separator: "\n\n")
        images = Array((earlier + current).flatMap(\.images).suffix(Self.imageLimit))
        if text.isEmpty, images.isEmpty { text = "Continue." }
    }

    private static let tags = ["earlier_conversation", "user", "assistant", "tool"]

    private static func transcript(_ messages: ArraySlice<ChatMessage>) -> String {
        var entries: [String] = []
        var size = 0
        for message in messages.reversed() {
            guard var text = text(of: message) else { continue }
            // One with a long file in it is worth more cut than gone.
            let room = historyLimit - size
            guard room > shortestEntry else { break }
            if text.count > room { text = UntrustedText.prefix(text, room) + "\n[…]" }
            size += text.count
            entries.append(entry(message, text))
        }
        guard !entries.isEmpty else { return "" }
        return """
            <earlier_conversation>
            \(entries.reversed().joined(separator: "\n"))
            </earlier_conversation>
            """
    }

    private static func text(of message: ChatMessage) -> String? {
        let parts = message.parts.compactMap { part -> String? in
            switch part {
            case .text(let text): text.isEmpty ? nil : text
            case .image: "[image]"
            case .file(let file): file.mention
            case .reference, .reasoning: nil
            case .toolCall(let call): "[used the tool \(call.name)]"
            case .toolResult(let result):
                "[tool result] " + UntrustedText.prefix(result.text, toolResultLimit)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    private static func entry(_ message: ChatMessage, _ text: String) -> String {
        // The tags are ours: text from a page or a message must not be able to close them.
        let text = tags.reduce(text) { $0.replacing("</\($1)>", with: "< /\($1)>") }
        return "<\(message.role.rawValue)>\n\(text)\n</\(message.role.rawValue)>"
    }
}

private extension ChatMessage {
    var images: [ImageAttachment] {
        parts.compactMap { if case .image(let image) = $0 { image } else { nil } }
    }
}
