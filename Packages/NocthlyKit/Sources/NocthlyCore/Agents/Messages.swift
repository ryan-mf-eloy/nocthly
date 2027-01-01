import Foundation

public struct ImageAttachment: Codable, Hashable, Sendable {
    public var data: Data
    /// "image/png" or "image/jpeg".
    public var mimeType: String

    public init(data: Data, mimeType: String) {
        self.data = data
        self.mimeType = mimeType
    }
}

public enum MessagePart: Codable, Hashable, Sendable {
    case text(String)
    case image(ImageAttachment)
    case file(FileAttachment)
    /// What an "@" of the text points to.
    case reference(MessageReference)
    /// `signature` is an opaque provider token that must be sent back unchanged with the text.
    case reasoning(text: String, signature: String?)
    case toolCall(ToolCall)
    case toolResult(ToolResult)
}

public struct ChatMessage: Codable, Hashable, Identifiable, Sendable {
    public enum Role: String, Codable, Sendable { case user, assistant, tool }

    public var id: UUID
    public var role: Role
    public var parts: [MessagePart]
    public var createdAt: Date
    /// The model that wrote an assistant message.
    public var model: ModelRef?

    public init(id: UUID = UUID(), role: Role, parts: [MessagePart], createdAt: Date = Date(), model: ModelRef? = nil) {
        self.id = id
        self.role = role
        self.parts = parts
        self.createdAt = createdAt
        self.model = model
    }

    public static func user(_ text: String, images: [ImageAttachment] = [], files: [FileAttachment] = []) -> ChatMessage {
        ChatMessage(role: .user, parts: images.map(MessagePart.image) + files.map(MessagePart.file) + [.text(text)])
    }

    public var text: String {
        parts.compactMap { if case .text(let text) = $0 { text } else { nil } }.joined()
    }

    public var files: [FileAttachment] {
        parts.compactMap { if case .file(let file) = $0 { file } else { nil } }
    }

    public var references: [MessageReference] {
        parts.compactMap { if case .reference(let reference) = $0 { reference } else { nil } }
    }

    public var toolCalls: [ToolCall] {
        parts.compactMap { if case .toolCall(let call) = $0 { call } else { nil } }
    }
}

public struct ToolCall: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var arguments: JSONValue

    public init(id: String, name: String, arguments: JSONValue) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }
}

public enum ToolContent: Codable, Hashable, Sendable {
    case text(String)
    case image(ImageAttachment)
    case link(url: String, title: String?)
}

public struct ToolResult: Codable, Hashable, Sendable {
    /// Why a call did not run to its end, when the tool itself did not fail.
    public enum Interruption: String, Codable, Sendable {
        /// The person said no, did not answer in time or blocked the tool.
        case notAllowed
        case cancelled
    }

    public var callID: String
    public var content: [ToolContent]
    /// Machine-readable result, when the tool has one. Widgets are built from it.
    public var structured: JSONValue?
    public var isError: Bool
    /// Data the server meant for its view only. Never sent to a model.
    public var meta: JSONValue?
    /// Set by the app, never by a server. Such a result is also an error, so the model reads why.
    public var interruption: Interruption?

    public init(
        callID: String, content: [ToolContent], structured: JSONValue? = nil, isError: Bool = false,
        meta: JSONValue? = nil, interruption: Interruption? = nil
    ) {
        self.callID = callID
        self.content = content
        self.structured = structured
        self.isError = isError
        self.meta = meta
        self.interruption = interruption
    }

    public static func text(_ text: String, callID: String, isError: Bool = false) -> ToolResult {
        ToolResult(callID: callID, content: [.text(text)], isError: isError)
    }

    /// - Parameter text: tells the model what happened.
    public static func interrupted(_ reason: Interruption, _ text: String, callID: String) -> ToolResult {
        ToolResult(callID: callID, content: [.text(text)], isError: true, interruption: reason)
    }

    public var text: String {
        content.compactMap {
            switch $0 {
            case .text(let text): text
            case .link(let url, let title): title.map { "\($0): \(url)" } ?? url
            case .image: nil
            }
        }.joined(separator: "\n")
    }
}
