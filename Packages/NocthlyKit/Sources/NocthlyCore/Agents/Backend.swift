import Foundation

public enum BackendID: String, Codable, CaseIterable, Sendable {
    case anthropicAPI, openAIAPI, geminiAPI
    /// The user's own installed, signed-in command-line apps.
    case claudeCLI, codexCLI, antigravityCLI
    case appleOnDevice

    /// Who answers when the person did not choose: the subscriptions they already pay for, then the keys, then the on-device model.
    public static let automaticOrder: [BackendID] = [.claudeCLI, .codexCLI, .antigravityCLI, .anthropicAPI, .openAIAPI, .geminiAPI, .appleOnDevice]

    public var usesSubscription: Bool {
        switch self {
        case .claudeCLI, .codexCLI, .antigravityCLI: true
        case .anthropicAPI, .openAIAPI, .geminiAPI, .appleOnDevice: false
        }
    }

    public var displayName: String {
        switch self {
        case .anthropicAPI: "Claude API"
        case .openAIAPI: "OpenAI API"
        case .geminiAPI: "Gemini API"
        case .claudeCLI: "Claude Agent"
        case .codexCLI: "Codex"
        case .antigravityCLI: "Antigravity"
        case .appleOnDevice: L("Apple no dispositivo", "Apple on-device")
        }
    }
}

public struct ModelRef: Codable, Hashable, Sendable {
    public var backend: BackendID
    /// Provider's model id. Empty means the backend's own default.
    public var model: String

    public init(backend: BackendID, model: String) {
        self.backend = backend
        self.model = model
    }
}

/// How much a model thinks before it answers, by the provider's own name for it.
///
/// An open set: every service has its own scale and adds to it, so a level saved today can be gone tomorrow.
public struct ReasoningEffort: RawRepresentable, Codable, Hashable, Sendable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// The provider's "none". Not called `none`, which an optional would read as nil.
    public static let off = Self(rawValue: "none")
    public static let minimal = Self(rawValue: "minimal")
    public static let low = Self(rawValue: "low")
    public static let medium = Self(rawValue: "medium")
    public static let high = Self(rawValue: "high")
    public static let xhigh = Self(rawValue: "xhigh")
    public static let max = Self(rawValue: "max")

    /// Lightest to heaviest. Levels outside it, such as Codex's "ultra", also change what the agent does, so they
    /// are never offered.
    public static let known: [Self] = [.off, .minimal, .low, .medium, .high, .xhigh, .max]

    /// The name to show.
    public var title: String {
        switch self {
        case .off: L("Sem raciocínio", "None")
        case .minimal: L("Mínimo", "Minimal")
        case .low: L("Baixo", "Low")
        case .medium: L("Médio", "Medium")
        case .high: L("Alto", "High")
        case .xhigh: L("Muito alto", "Very high")
        case .max: L("Máximo", "Max")
        default: rawValue.capitalized
        }
    }
}

public struct ModelInfo: Codable, Hashable, Identifiable, Sendable {
    public var ref: ModelRef
    public var name: String
    /// A few words on what sets the model apart, in the interface's language. Nil when Nocthly does not know it.
    public var detail: String?
    public var supportsImages: Bool
    /// The levels the model accepts, lightest first. Empty when there is nothing to choose.
    public var efforts: [ReasoningEffort]
    /// The level the service uses when none is chosen. Nil when it is not known.
    public var defaultEffort: ReasoningEffort?
    /// A newer model took its place. Pickers can fold these away.
    public var isPrevious: Bool
    public var id: ModelRef { ref }

    /// - Parameter defaultEffort: ignored when the model does not accept it.
    public init(
        ref: ModelRef, name: String, detail: String? = nil, supportsImages: Bool = true,
        efforts: [ReasoningEffort] = [], defaultEffort: ReasoningEffort? = nil, isPrevious: Bool = false
    ) {
        self.ref = ref
        self.name = name
        self.detail = detail
        self.supportsImages = supportsImages
        self.efforts = efforts
        self.defaultEffort = defaultEffort.flatMap { efforts.contains($0) ? $0 : nil }
        self.isPrevious = isPrevious
    }

    /// The level to use for a wish: the same one, or the heaviest below it, or the lightest there is.
    /// Nil when the model has no levels.
    public func effort(closestTo wish: ReasoningEffort) -> ReasoningEffort? {
        if efforts.contains(wish) { return wish }
        let scale = ReasoningEffort.known
        guard let limit = scale.firstIndex(of: wish) else { return defaultEffort }
        return efforts.last { scale.firstIndex(of: $0).map { $0 < limit } ?? false } ?? efforts.first
    }
}

public enum BackendAvailability: Hashable, Sendable {
    case ready(detail: String?)
    case needsKey
    case notInstalled(installHint: String)
    case needsLogin(command: String)
    case unavailable(reason: String)

    public var isReady: Bool { if case .ready = self { true } else { false } }
}

public struct AgentRequest: Sendable {
    public var model: String
    public var system: String
    public var messages: [ChatMessage]
    public var tools: [ToolDescriptor]
    public var maxOutputTokens: Int
    /// How much to think. Nil leaves it to the service. Backends replace a level the model does not accept.
    public var effort: ReasoningEffort?
    /// Continues a backend-side session (command-line backends only).
    public var sessionID: String?
    /// False when nothing will continue this request, so a command-line app should not save it to its own history.
    public var keepsSession: Bool
    /// The bytes of the files that go whole, by id. Only services whose models open them get any. `.file` parts that are not
    /// here are only a mention.
    public var originals: [UUID: Data] = [:]

    public init(
        model: String, system: String, messages: [ChatMessage], tools: [ToolDescriptor] = [],
        maxOutputTokens: Int = 8192, effort: ReasoningEffort? = nil, sessionID: String? = nil, keepsSession: Bool = true
    ) {
        self.model = model
        self.system = system
        self.messages = messages
        self.tools = tools
        self.maxOutputTokens = maxOutputTokens
        self.effort = effort
        self.sessionID = sessionID
        self.keepsSession = keepsSession
    }
}

public enum StopReason: String, Codable, Sendable { case endTurn, toolUse, maxTokens, refusal, cancelled }

public struct TokenUsage: Codable, Hashable, Sendable {
    public var input: Int
    public var output: Int
    public init(input: Int = 0, output: Int = 0) {
        self.input = input
        self.output = output
    }
}

/// One stream vocabulary for every provider.
public enum AgentEvent: Hashable, Sendable {
    /// A command-line backend's session, to pass back as `AgentRequest.sessionID`.
    case session(id: String)
    case textDelta(String)
    case reasoningDelta(String)
    /// The finished reasoning block with its opaque signature, for providers that require it back.
    case reasoning(text: String, signature: String?)
    case toolCallStarted(id: String, name: String)
    case toolCall(ToolCall)
    /// Only from backends that run tools themselves.
    case toolResult(ToolResult)
    case usage(TokenUsage)
    case completed(StopReason)
}

public enum AgentError: Error, Hashable, Sendable {
    case missingKey(BackendID)
    case unauthorized(BackendID)
    case rateLimited(retryAfter: TimeInterval?)
    case overloaded
    case network(String)
    case invalidResponse(String)
    case processFailed(exitCode: Int32, message: String)
    case unavailable(String)
}

public protocol AgentBackend: Sendable {
    var id: BackendID { get }
    /// True when the backend runs its own tool loop and reaches Nocthly's tools through the bridge.
    var runsToolLoop: Bool { get }
    func availability() async -> BackendAvailability
    /// The models to choose from: the newest and most capable first, the previous generations last.
    func models() async throws -> [ModelInfo]
    /// Ends with `.completed` or throws. Cancelling the consuming task stops the provider.
    func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error>
}

/// What a request is for. Settings map each purpose to a model.
public enum ModelPurpose: String, Codable, CaseIterable, CodingKeyRepresentable, Sendable {
    case assistant, meetingAnswer, summary, quick
}

/// One-shot generation for features that do not need a conversation.
public protocol TextGenerating: Sendable {
    func generate(system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose) async throws -> String
    /// Streams the accumulated text so far.
    func streamText(system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose)
        -> AsyncThrowingStream<String, any Error>
}

/// What the assistant screen shows while a turn runs.
public enum AssistantUpdate: Hashable, Sendable {
    /// A file is being read for a model that does not open it. `nil` when that is over.
    case reading(FileAttachment?)
    /// The message being written; replaces the previous version with the same id.
    case message(ChatMessage)
    case toolStarted(ToolCall, ToolDescriptor?)
    case toolFinished(ToolResult, WidgetModel?)
    case usage(TokenUsage)
    case finished(StopReason)
}

public struct AssistantContext: Hashable, Sendable {
    /// Extra facts for this turn, e.g. the running meeting. Marked as untrusted data in the prompt.
    public var notes: [String]
    public var images: [ImageAttachment]
    /// Already in `AttachmentsRepository`.
    public var files: [FileAttachment]
    /// What the text points to with "@".
    public var references: [MessageReference]
    public var purpose: ModelPurpose
    /// The project of a conversation that this turn starts. One that exists keeps its own.
    public var projectID: UUID?
    public init(
        notes: [String] = [], images: [ImageAttachment] = [], files: [FileAttachment] = [], references: [MessageReference] = [],
        purpose: ModelPurpose = .assistant, projectID: UUID? = nil
    ) {
        self.notes = notes
        self.images = images
        self.files = files
        self.references = references
        self.purpose = purpose
        self.projectID = projectID
    }
}

public protocol AssistantService: Sendable {
    /// Runs a whole turn, tools and approvals included, and saves the conversation.
    func send(_ text: String, in conversationID: UUID, context: AssistantContext)
        -> AsyncThrowingStream<AssistantUpdate, any Error>
}
