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

    /// What the person still says before it goes. An argument inside another is written as a path: `comments.0.content`.
    public enum Input: Codable, Hashable, Sendable {
        /// Goes to the argument with this name.
        case text(argument: String, isRequired: Bool)
        /// Without options yet when they come from the action's question.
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

    /// What the result did not say and the action cannot go without. Asked of the service when the person opens the action.
    public struct Question: Codable, Hashable, Sendable {
        public enum Subject: Codable, Hashable, Sendable {
            /// Who the person is there, for the argument at this path. Added to the others when it holds a list.
            case person(argument: String)
            /// That the person is somebody else than this one.
            case otherThan(String)
            /// `byName`: the argument takes what each is called instead of its id.
            case choices(byName: Bool)
            /// The last message of a mail conversation, and who to answer.
            case lastMessage
            case failedRun(argument: String)
            /// The number of the last message of a conversation, which a service takes to know nothing came since.
            case newestMessage(argument: String)
            case head(argument: String)
        }

        /// The server's own name for a tool that only reads.
        public var tool: String
        public var arguments: JSONValue
        public var subject: Subject

        public init(tool: String, arguments: JSONValue, subject: Subject) {
            self.tool = tool
            self.arguments = arguments
            self.subject = subject
        }
    }

    public var kind: Kind
    public var connectionID: UUID
    /// The `toolKey` the connection had. It gets another one with somebody else's account, and what was drawn for the first
    /// person must not act as the second.
    public var toolKey: String?
    /// The server's own name for the tool.
    public var tool: String
    public var arguments: JSONValue
    public var input: Input?
    /// What it is done to, by what tells it there from everything else: the `thing` of its row.
    public var thing: String
    /// What people there call that thing, e.g. "acme/app#42". `nil` when it only has a title.
    public var name: String?
    public var question: Question?
    public var id: String { "\(kind.rawValue)/\(tool)" }

    public init(
        kind: Kind, connectionID: UUID, toolKey: String? = nil, tool: String, arguments: JSONValue, input: Input? = nil, thing: String = "",
        name: String? = nil, question: Question? = nil
    ) {
        self.kind = kind
        self.connectionID = connectionID
        self.toolKey = toolKey
        self.tool = tool
        self.arguments = arguments
        self.input = input
        self.thing = thing
        self.name = name
        self.question = question
    }

    /// The arguments with what the person wrote or chose in its place.
    public func arguments(with input: String?) -> JSONValue {
        guard let input else { return arguments }
        return switch self.input {
        case .text(let path, _)?, .choice(let path, _)?: arguments.setting(.string(input), at: path)
        case nil: arguments
        }
    }
}

extension JSONValue {
    /// What is at a path such as `comments.0.content`.
    public func value(at path: String) -> JSONValue? {
        path.split(separator: ".").reduce(Optional(self)) { value, step in
            Int(step).map { value?[$0] } ?? value?[String(step)]
        }
    }

    /// The same with `value` at the path, making what is missing on the way.
    public func setting(_ value: JSONValue, at path: String) -> JSONValue { setting(value, at: path.split(separator: ".")[...]) }

    private func setting(_ value: JSONValue, at path: ArraySlice<Substring>) -> JSONValue {
        guard let step = path.first else { return value }
        let rest = path.dropFirst()
        if let index = Int(step) {
            var items = arrayValue ?? []
            guard index <= items.count else { return self }
            if index == items.count { items.append(.null) }
            items[index] = items[index].setting(value, at: rest)
            return .array(items)
        }
        var object = objectValue ?? [:]
        object[String(step)] = (object[String(step)] ?? .null).setting(value, at: rest)
        return .object(object)
    }
}

/// Carries out the actions of the widgets.
public protocol WidgetActing: Sendable {
    /// Called when the person opens an action with a `question`: the same action without it, complete.
    func prepare(_ action: WidgetAction, in conversationID: UUID?) async throws -> WidgetAction
    /// Called after the person confirmed it on the widget, which is the approval. A tool that destroys is still asked about by
    /// the usual way. Throws reasons that can be shown.
    /// - Parameters:
    ///   - input: what was written or chosen for `action.input`.
    ///   - conversationID: the assistant learns there, in its next turn, what was done.
    /// - Returns: what was done, with the thing as it is now when the service tells.
    func perform(_ action: WidgetAction, input: String?, in conversationID: UUID?) async throws -> WidgetDeed
    /// What was done on the widgets of a conversation, the oldest first.
    func deeds(in conversationID: UUID) async -> [WidgetDeed]
}

extension WidgetActing {
    public func prepare(_ action: WidgetAction, in conversationID: UUID?) async throws -> WidgetAction { action }
    public func deeds(in conversationID: UUID) async -> [WidgetDeed] { [] }
}

/// Why an action of a widget did not happen.
public enum WidgetActionError: LocalizedError, Hashable, Sendable {
    /// The connection is gone, off, outside the project, or does not have the tool any more.
    case unavailable
    case blocked
    /// The person said no when asked by the usual way.
    case notApproved
    /// GitHub lets nobody approve their own work.
    case isOwn
    /// The service did not say what is needed: the choices, the failed run.
    case unknown
    /// There is no check to run again.
    case nothingFailed
    /// It wants to be finished in its own form.
    case needsBrowser
    /// In the service's words.
    case refused(String)

    /// Whether trying the same again could end in another way.
    public var canRetry: Bool {
        switch self {
        case .unavailable, .blocked, .isOwn, .needsBrowser: false
        case .notApproved, .unknown, .nothingFailed, .refused: true
        }
    }

    public var errorDescription: String? {
        switch self {
        case .unavailable: L("Esta conexão não está mais disponível para isso.", "This connection is no longer available for this.")
        case .blocked: L("Você bloqueou esta ação nas Conexões.", "You blocked this action in Connections.")
        case .notApproved: L("Você não aprovou.", "You did not approve it.")
        case .isOwn: L("O pull request é seu. O GitHub não deixa revisar o próprio.", "This pull request is yours. GitHub does not let you review your own.")
        case .unknown: L("O serviço não disse o que falta para fazer isso.", "The service did not say what is needed for this.")
        case .nothingFailed: L("Nenhuma verificação falhou.", "None of the checks failed.")
        case .needsBrowser: L("O serviço pede para terminar isso no navegador.", "The service wants this to be finished in the browser.")
        case .refused(let words): words
        }
    }
}
