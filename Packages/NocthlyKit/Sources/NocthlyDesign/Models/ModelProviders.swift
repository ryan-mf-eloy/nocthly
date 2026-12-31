import NocthlyCore

/// A way to reach models, as `NModelPicker` needs it.
public nonisolated struct NModelProvider: Identifiable, Hashable, Sendable {
    public var id: BackendID
    /// What tells it from the other way to the same company, e.g. "Claude Agent" and "Claude API".
    public var name: String
    /// It answers now: it has a key, or the person is signed in.
    public var isReady: Bool

    public init(id: BackendID, name: String, isReady: Bool) {
        self.id = id
        self.name = name
        self.isReady = isReady
    }
}

/// A company, which is what people know. The app of its subscription and its API are two ways to the same models.
nonisolated struct ModelMaker: Identifiable, Hashable, Sendable {
    enum ID: CaseIterable, Sendable { case anthropic, openAI, google, apple }

    let id: ID
    /// The subscription first: it is already paid for.
    let ways: [NModelProvider]

    var isReady: Bool { ways.contains(where: \.isReady) }
    var readyWays: [NModelProvider] { ways.filter(\.isReady) }
    /// Those to choose from. The one in use stays when it no longer answers, or nobody would see why nothing works.
    func openWays(using shown: BackendID?) -> [NModelProvider] { ways.filter { $0.isReady || $0.id == shown } }

    /// Companies in the order the providers came in, those that answer now first.
    static func makers(of providers: [NModelProvider]) -> [ModelMaker] {
        var order: [ID] = []
        for provider in providers where !order.contains(ID(provider.id)) { order.append(ID(provider.id)) }
        let makers = order.map { id in
            let ways = providers.filter { ID($0.id) == id }
            return ModelMaker(id: id, ways: ways.filter(\.id.usesSubscription) + ways.filter { !$0.id.usesSubscription })
        }
        return makers.filter(\.isReady) + makers.filter { !$0.isReady }
    }

    func has(_ backend: BackendID?) -> Bool { ways.contains { $0.id == backend } }

    var name: String { ways[0].id.makerName }
    var mark: String { ways[0].id.makerMark }
}

nonisolated extension BackendID {
    /// What people call whoever answers, whatever the way to it.
    public var makerName: String {
        switch ModelMaker.ID(self) {
        case .anthropic: "Claude"
        case .openAI: "ChatGPT"
        case .google: "Gemini"
        case .apple: L("Neste Mac", "On this Mac")
        }
    }

    /// The mark that goes with `makerName`, for `ServiceIcon`.
    public var makerMark: String {
        switch ModelMaker.ID(self) {
        case .anthropic: "claude"
        case .openAI: "openai"
        case .google: "gemini"
        case .apple: "apple"
        }
    }
}

nonisolated extension ModelMaker.ID {
    init(_ backend: BackendID) {
        self = switch backend {
        case .anthropicAPI, .claudeCLI: .anthropic
        case .openAIAPI, .codexCLI: .openAI
        case .geminiAPI, .antigravityCLI: .google
        case .appleOnDevice: .apple
        }
    }
}

nonisolated extension ModelInfo {
    /// The name beside the mark of its maker, which already says "Claude".
    public var shortName: String {
        // The default of an account has no name of its own: what it stands for says more.
        if ref.model.isEmpty, ref.backend.usesSubscription, let detail, !detail.isEmpty { return Self.short(detail) }
        // Until the service tells the name, all there is of it is the id.
        return Self.short(name == ref.model ? Self.spelled(name) : name)
    }

    /// "claude-opus-5-6" as "Claude Opus 5.6", and "gpt-6.3-astra" as "GPT-6.3 Astra".
    private static func spelled(_ id: String) -> String {
        id.split(separator: "-").reduce(into: "") { name, part in
            let isNumber = part.allSatisfy { $0.isNumber || $0 == "." }
            // A date of eight digits says nothing to a person.
            if isNumber, part.count == 8 { return }
            if part == "gpt" { return name += "GPT" }
            let joint = isNumber && name.hasSuffix("GPT") ? "-" : isNumber && name.last?.isNumber == true ? "." : name.isEmpty ? "" : " "
            name += joint + part.prefix(1).uppercased() + part.dropFirst()
        }
    }

    private static func short(_ name: String) -> String {
        name.hasPrefix("Claude ") ? String(name.dropFirst(7)) : name
    }
}

nonisolated extension BackendID {
    /// Its name inside a sentence: "a API do Claude", "o Codex". After "de" the article joins it: "da API do Claude".
    public var nameInText: String {
        switch self {
        case .anthropicAPI: L("a API do Claude", "the Claude API")
        case .openAIAPI: L("a API da OpenAI", "the OpenAI API")
        case .geminiAPI: L("a API do Gemini", "the Gemini API")
        case .claudeCLI, .codexCLI, .antigravityCLI: L("o \(displayName)", displayName)
        case .appleOnDevice: L("o modelo deste Mac", "the model on this Mac")
        }
    }
}
