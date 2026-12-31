import Foundation

public enum BackendID: String, Codable, CaseIterable, Sendable {
    case anthropicAPI, openAIAPI, geminiAPI
    /// The user's own installed, signed-in command-line apps.
    case claudeCLI, codexCLI, antigravityCLI
    case appleOnDevice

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

public struct ModelInfo: Codable, Hashable, Identifiable, Sendable {
    public var ref: ModelRef
    public var name: String
    public var supportsImages: Bool
    public var id: ModelRef { ref }

    public init(ref: ModelRef, name: String, supportsImages: Bool = true) {
        self.ref = ref
        self.name = name
        self.supportsImages = supportsImages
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
    /// Continues a backend-side session (command-line backends only).
    public var sessionID: String?
    /// False when nothing will continue this request, so a command-line app should not save it to its own history.
    public var keepsSession: Bool

    public init(
        model: String, system: String, messages: [ChatMessage], tools: [ToolDescriptor] = [],
        maxOutputTokens: Int = 8192, sessionID: String? = nil, keepsSession: Bool = true
    ) {
        self.model = model
        self.system = system
        self.messages = messages
        self.tools = tools
        self.maxOutputTokens = maxOutputTokens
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
    public var purpose: ModelPurpose
    public init(notes: [String] = [], images: [ImageAttachment] = [], purpose: ModelPurpose = .assistant) {
        self.notes = notes
        self.images = images
        self.purpose = purpose
    }
}

public protocol AssistantService: Sendable {
    /// Runs a whole turn, tools and approvals included, and saves the conversation.
    func send(_ text: String, in conversationID: UUID, context: AssistantContext)
        -> AsyncThrowingStream<AssistantUpdate, any Error>
}
