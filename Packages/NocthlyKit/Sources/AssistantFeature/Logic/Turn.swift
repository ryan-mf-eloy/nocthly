import Foundation
import NocthlyCore

/// A picture in the composer or in a sent question. Compared by id, since the data is large and never changes.
nonisolated struct AttachedImage: Hashable, Identifiable, Sendable {
    let id: String
    let attachment: ImageAttachment

    init(_ attachment: ImageAttachment, id: String = UUID().uuidString) {
        self.id = id
        self.attachment = attachment
    }

    static func == (left: Self, right: Self) -> Bool { left.id == right.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// A question and everything that came after it, ready to be drawn.
nonisolated struct Turn: Hashable, Identifiable, Sendable {
    struct Block: Hashable, Identifiable, Sendable {
        enum Content: Hashable, Sendable {
            case reasoning(String)
            case tools([ToolActivity])
            case answer(String)
        }

        /// Its place in the turn, which stays the same while more is written.
        let id: Int
        var content: Content
    }

    let id: UUID
    let question: String
    let images: [AttachedImage]
    let files: [FileAttachment]
    let references: [MessageReference]
    private(set) var blocks: [Block] = []
    /// The model that wrote the last part.
    private(set) var model: ModelRef?

    /// - Parameters:
    ///   - messages: from a question up to the next one. The first part of a conversation may have no question.
    ///   - tools: by call id. Calls without an entry are left out.
    init?(_ messages: ArraySlice<ChatMessage>, tools: [String: ToolActivity]) {
        guard let first = messages.first else { return nil }
        id = first.id
        question = first.role == .user ? first.text : ""
        images = Self.images(in: first)
        files = first.role == .user ? first.files : []
        references = first.role == .user ? first.references : []
        for message in messages where message.role == .assistant {
            if let model = message.model { self.model = model }
            var continuesText = false
            for part in message.parts {
                switch part {
                case .text(let text):
                    add(text, continuing: continuesText)
                    continuesText = true
                case .reasoning(let text, _):
                    addReasoning(text)
                    continuesText = false
                case .toolCall(let call):
                    if let tool = tools[call.id] { add(tool) }
                    continuesText = false
                case .image, .file, .reference, .toolResult:
                    break
                }
            }
        }
    }

    /// Everything the model wrote as an answer, for copying.
    var answer: String {
        blocks.compactMap { if case .answer(let text) = $0.content { text } else { nil } }.joined(separator: "\n\n")
    }

    var tools: [ToolActivity] {
        blocks.flatMap { block -> [ToolActivity] in if case .tools(let tools) = block.content { tools } else { [] } }
    }

    static func turns(_ messages: [ChatMessage], tools: [String: ToolActivity]) -> [Turn] {
        var starts = messages.indices.filter { messages[$0].role == .user }
        if starts.first != messages.startIndex, !messages.isEmpty { starts.insert(messages.startIndex, at: 0) }
        return starts.indices.compactMap { index in
            let end = index + 1 < starts.count ? starts[index + 1] : messages.endIndex
            return Turn(messages[starts[index]..<end], tools: tools)
        }
    }

    private static func images(in message: ChatMessage) -> [AttachedImage] {
        guard message.role == .user else { return [] }
        return message.parts.enumerated().compactMap { index, part in
            guard case .image(let image) = part else { return nil }
            return AttachedImage(image, id: "\(message.id)-\(index)")
        }
    }

    private mutating func add(_ text: String, continuing: Bool) {
        let isBlank = text.allSatisfy(\.isWhitespace)
        if case .answer(let before)? = blocks.last?.content {
            if continuing { blocks[blocks.count - 1].content = .answer(before + text) }
            else if !isBlank { blocks[blocks.count - 1].content = .answer(before + "\n\n" + text) }
        } else if !isBlank {
            append(.answer(text))
        }
    }

    private mutating func addReasoning(_ text: String) {
        guard text.contains(where: { !$0.isWhitespace }) else { return }
        if case .reasoning(let before)? = blocks.last?.content {
            blocks[blocks.count - 1].content = .reasoning(before + "\n\n" + text)
        } else {
            append(.reasoning(text))
        }
    }

    private mutating func add(_ tool: ToolActivity) {
        if case .tools(let before)? = blocks.last?.content {
            guard !before.contains(where: { $0.id == tool.id }) else { return }
            blocks[blocks.count - 1].content = .tools(before + [tool])
        } else {
            append(.tools([tool]))
        }
    }

    private mutating func append(_ content: Block.Content) { blocks.append(Block(id: blocks.count, content: content)) }
}

/// How the last turn ended, when it was not with a plain answer.
nonisolated enum TurnOutcome: Hashable, Sendable {
    case stopped
    /// The answer reached the longest size allowed.
    case cut
    /// A stored question that never got an answer.
    case unanswered
    case failed(message: String, needsSettings: Bool)

    init(_ error: any Error) {
        let needsSettings = switch error as? AgentError {
        case .missingKey, .unauthorized, .unavailable: true
        default: false
        }
        self = .failed(message: error.localizedDescription, needsSettings: needsSettings)
    }
}
