import Foundation

/// Something the person can do to a thing in a widget, where it is. It is one call to a tool of the connection the thing came
/// from, already filled in with what identifies it. The widget only has the actions whose tool that server really has.
public struct WidgetAction: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case approve, requestChanges, comment, merge, close, reopen, rerun
        case assignToMe, setStatus
        case reply, archive, trash
        case accept, decline, maybe
    }

    /// What the person still says before it goes.
    public enum Input: Codable, Hashable, Sendable {
        /// Goes to the argument with this name.
        case text(argument: String, isRequired: Bool)
        case choice(argument: String, options: [Option])
    }

    public struct Option: Codable, Hashable, Identifiable, Sendable {
        /// The value of the argument.
        public var id: String
        public var title: String
        public init(id: String, title: String) {
            self.id = id
            self.title = title
        }
    }

    public var kind: Kind
    public var connectionID: UUID
    /// The server's own name for the tool.
    public var tool: String
    public var arguments: JSONValue
    public var input: Input?
    public var id: String { "\(kind.rawValue)/\(tool)" }

    public init(kind: Kind, connectionID: UUID, tool: String, arguments: JSONValue, input: Input? = nil) {
        self.kind = kind
        self.connectionID = connectionID
        self.tool = tool
        self.arguments = arguments
        self.input = input
    }
}

/// Carries out the actions of the widgets.
public protocol WidgetActing: Sendable {
    /// Called after the person confirmed it on the widget, which is the approval. A tool that destroys is still asked about by
    /// the usual way. Throws reasons that can be shown.
    /// - Parameters:
    ///   - input: what was written or chosen for `action.input`.
    ///   - conversationID: the assistant learns there, in its next turn, what was done.
    /// - Returns: the thing as it is now, when the service tells.
    func perform(_ action: WidgetAction, input: String?, in conversationID: UUID?) async throws -> WidgetModel?
}
