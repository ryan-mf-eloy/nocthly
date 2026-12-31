import Foundation
import Observation

/// Something another screen wants to ask the assistant.
public struct AssistantDraft: Hashable, Sendable {
    public var text: String
    public var context: AssistantContext
    /// Files of this Mac to attach. The assistant copies them.
    public var files: [URL]
    /// Sends at once instead of leaving the text in the field.
    public var sendsNow: Bool

    public init(text: String = "", context: AssistantContext = AssistantContext(), files: [URL] = [], sendsNow: Bool = false) {
        self.text = text
        self.context = context
        self.files = files
        self.sendsNow = sendsNow
    }
}

/// Carries a draft from one screen to the assistant, since the screens do not know each other.
@MainActor
@Observable
public final class AssistantHandoff {
    public private(set) var draft: AssistantDraft?

    public init() {}

    /// Leaves the draft and opens a new conversation.
    public func ask(_ draft: AssistantDraft, in notch: NotchModel) {
        self.draft = draft
        // Something was left to be written.
        if draft.sendsNow { notch.send(.open(.assistant(conversation: nil))) } else { notch.write(in: .assistant(conversation: nil)) }
    }

    /// The assistant's screen takes the draft once.
    public func take() -> AssistantDraft? {
        defer { draft = nil }
        return draft
    }
}
