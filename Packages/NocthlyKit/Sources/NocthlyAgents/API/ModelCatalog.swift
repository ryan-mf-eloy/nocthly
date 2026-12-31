import Foundation
import NocthlyCore

/// What Nocthly knows about each provider's models that their lists leave out: the levels of reasoning, the default
/// one, a few words of description and which ones were replaced. From their documentation on 31 December 2026.
///
/// A model that is not here still works. It only has no description and, unless its list says otherwise, no levels.
struct ModelCatalog: Sendable {
    struct Entry: Sendable {
        var id: String
        var name: String
        var efforts: [ReasoningEffort]
        var defaultEffort: ReasoningEffort?
        var strength: Strength?
        var isPrevious: Bool

        init(
            _ id: String, _ name: String, _ efforts: [ReasoningEffort], standard: ReasoningEffort? = nil,
            _ strength: Strength? = nil, isPrevious: Bool = false
        ) {
            self.id = id
            self.name = name
            self.efforts = efforts
            defaultEffort = standard
            self.strength = strength
            self.isPrevious = isPrevious
        }
    }

    /// What sets a model apart. The words depend on the interface's language, so they are made when asked for.
    enum Strength: Sendable {
        case mostCapable, complexWork, balanced, everydayWork, fastAndCheap, fastest, cheapest

        var text: String {
            switch self {
            case .mostCapable: L("o mais capaz", "most capable")
            case .complexWork: L("para trabalho complexo", "for complex work")
            case .balanced: L("equilíbrio", "balanced")
            case .everydayWork: L("para o dia a dia", "for everyday work")
            case .fastAndCheap: L("rápido e econômico", "fast and affordable")
            case .fastest: L("o mais rápido", "fastest")
            case .cheapest: L("o mais econômico", "most affordable")
            }
        }
    }

    let backend: BackendID
    /// The provider's lines of models, most capable first.
    let families: [String]
    /// What to offer when the service cannot be asked.
    let offline: [String]
    private let entries: [String: Entry]

    init(backend: BackendID, families: [String], offline: [String], _ entries: [Entry]) {
        self.backend = backend
        self.families = families
        self.offline = offline
        self.entries = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Dated copies count as the model they are a copy of.
    subscript(id: String) -> Entry? { entries[id] ?? entries[Self.undated(id)] }

    func info(_ id: String) -> ModelInfo? {
        self[id].map { entry in
            ModelInfo(
                ref: ModelRef(backend: backend, model: id), name: entry.name, detail: entry.strength?.text,
                efforts: entry.efforts, defaultEffort: entry.defaultEffort, isPrevious: entry.isPrevious
            )
        }
    }

    var offlineModels: [ModelInfo] { arranged(offline.compactMap { id in info(id).map { (id, $0) } }) }

    /// "claude-opus-4-5-20251101" and "gpt-6-luna-2026-04-02" without their dates.
    static func undated(_ id: String) -> String {
        id.replacing(/-(\d{8}|\d{4}-\d{2}-\d{2})$/, with: "")
    }
}

// MARK: - Order

extension ModelCatalog {
    /// "claude-opus-5-6" is version 5.6 of the "opus" family.
    private struct Lineage {
        var family: String
        var version: [Int]
        var isPreview: Bool

        init(_ id: String) {
            let words = ModelCatalog.undated(id).split(separator: "-").dropFirst()
            let numbers = words.filter { $0.allSatisfy { $0.isNumber || $0 == "." } }
            version = numbers.flatMap { $0.split(separator: ".") }.compactMap { Int($0) }
            isPreview = words.contains("preview")
            family = words.filter { !numbers.contains($0) && $0 != "preview" }.joined(separator: "-")
        }

        func isOlder(than other: Lineage) -> Bool { version.lexicographicallyPrecedes(other.version) }
    }

    /// Newest and most capable first, previous generations after. Lists change faster than this file, so a model is
    /// also previous when its own family has a newer one, or when it is from an older generation than the others.
    /// - Parameter models: each with the provider's full id, which its reference may shorten.
    func arranged(_ models: [(id: String, info: ModelInfo)]) -> [ModelInfo] {
        let found = models.map { (lineage: Lineage($0.id), info: $0.info) }
        let generation = (found.filter { families.contains($0.lineage.family) }.map(\.lineage) + current)
            .compactMap(\.version.first).max() ?? 0
        let ranked = found.map { lineage, info -> (lineage: Lineage, rank: Int, info: ModelInfo) in
            let hasNewer = found.contains {
                $0.lineage.family == lineage.family && !$0.lineage.isPreview && lineage.isOlder(than: $0.lineage)
            }
            let own = lineage.version.first ?? generation
            var info = info
            info.isPrevious = info.isPrevious || hasNewer || (!families.contains(lineage.family) && own < generation)
            let rank = families.firstIndex(of: lineage.family) ?? (own > generation ? -1 : families.count)
            return (lineage, rank, info)
        }
        return ranked.sorted { first, second in
            if first.info.isPrevious != second.info.isPrevious { return second.info.isPrevious }
            if !first.info.isPrevious, first.rank != second.rank { return first.rank < second.rank }
            if first.lineage.version != second.lineage.version { return second.lineage.isOlder(than: first.lineage) }
            return (first.rank, first.info.ref.model) < (second.rank, second.info.ref.model)
        }.map(\.info)
    }

    private var current: [Lineage] { entries.values.filter { !$0.isPrevious }.map { Lineage($0.id) } }
}

// MARK: - Providers

private let lowToHigh: [ReasoningEffort] = [.low, .medium, .high]
private let lowToExtraHigh: [ReasoningEffort] = lowToHigh + [.xhigh]
private let lowToMax: [ReasoningEffort] = lowToExtraHigh + [.max]
private let noneToMax: [ReasoningEffort] = [.off] + lowToMax
private let noneToExtraHigh: [ReasoningEffort] = [.off] + lowToExtraHigh
private let minimalToHigh: [ReasoningEffort] = [.minimal] + lowToHigh

extension ModelCatalog {
    /// The list says which levels each model accepts, but not which one is the default.
    static let anthropic = ModelCatalog(
        backend: .anthropicAPI, families: ["fable", "mythos", "opus", "sonnet", "haiku"],
        offline: ["claude-fable-5-2", "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5", "claude-opus-5-5"], [
            Entry("claude-fable-5-2", "Claude Fable 5.2", lowToMax, standard: .high, .mostCapable),
            Entry("claude-opus-5-6", "Claude Opus 5.6", lowToMax, standard: .medium, .complexWork),
            Entry("claude-sonnet-5-6", "Claude Sonnet 5.6", lowToMax, standard: .medium, .balanced),
            Entry("claude-haiku-5-5", "Claude Haiku 5.5", lowToMax, standard: .medium, .fastest),
            Entry("claude-opus-5-5", "Claude Opus 5.5", lowToMax, standard: .medium, isPrevious: true),
            Entry("claude-sonnet-5-5", "Claude Sonnet 5.5", lowToMax, standard: .high, isPrevious: true),
            Entry("claude-fable-5-1", "Claude Fable 5.1", lowToMax, standard: .high, isPrevious: true),
            Entry("claude-fable-5", "Claude Fable 5", lowToMax, standard: .high, isPrevious: true),
            Entry("claude-opus-5", "Claude Opus 5", lowToMax, standard: .high, isPrevious: true),
            Entry("claude-sonnet-5", "Claude Sonnet 5", lowToMax, standard: .high, isPrevious: true),
            Entry("claude-opus-4-8", "Claude Opus 4.8", lowToMax, standard: .high, isPrevious: true),
            Entry("claude-opus-4-7", "Claude Opus 4.7", lowToMax, standard: .high, isPrevious: true),
            Entry("claude-opus-4-6", "Claude Opus 4.6", lowToHigh + [.max], standard: .high, isPrevious: true),
            Entry("claude-sonnet-4-6", "Claude Sonnet 4.6", lowToHigh + [.max], standard: .high, isPrevious: true),
            Entry("claude-opus-4-5", "Claude Opus 4.5", lowToHigh, standard: .high, isPrevious: true),
            Entry("claude-haiku-4-5", "Claude Haiku 4.5", [], isPrevious: true),
        ]
    )

    /// The list has nothing but ids and dates.
    static let openAI = ModelCatalog(
        backend: .openAIAPI, families: ["astra", "sol", "terra", "luna"],
        offline: ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"], [
            Entry("gpt-6.3-astra", "GPT-6.3 Astra", lowToMax, standard: .medium, .mostCapable),
            Entry("gpt-6.2-sol", "GPT-6.2 Sol", lowToMax, standard: .medium, .everydayWork),
            Entry("gpt-6.1-terra", "GPT-6.1 Terra", noneToMax, standard: .medium, .fastAndCheap),
            Entry("gpt-6-luna", "GPT-6 Luna", noneToMax, standard: .medium, .cheapest),
            Entry("gpt-6.2-astra", "GPT-6.2 Astra", lowToMax, standard: .medium, isPrevious: true),
            Entry("gpt-6.1-sol", "GPT-6.1 Sol", lowToMax, standard: .medium, isPrevious: true),
            Entry("gpt-6-astra", "GPT-6 Astra", lowToMax, standard: .medium, isPrevious: true),
            Entry("gpt-6-sol", "GPT-6 Sol", noneToMax, standard: .medium, isPrevious: true),
            Entry("gpt-5.6-sol", "GPT-5.6 Sol", noneToMax, standard: .medium, isPrevious: true),
            Entry("gpt-5.6-terra", "GPT-5.6 Terra", noneToMax, standard: .medium, isPrevious: true),
            Entry("gpt-5.6-luna", "GPT-5.6 Luna", noneToMax, standard: .medium, isPrevious: true),
            Entry("gpt-5.5", "GPT-5.5", noneToExtraHigh, standard: .medium, isPrevious: true),
            Entry("gpt-5.5-pro", "GPT-5.5 Pro", [.medium, .high, .xhigh], standard: .high, isPrevious: true),
            Entry("gpt-5.4", "GPT-5.4", noneToExtraHigh, standard: .off, isPrevious: true),
            Entry("gpt-5.4-mini", "GPT-5.4 Mini", noneToExtraHigh, standard: .off, isPrevious: true),
            Entry("gpt-5.4-pro", "GPT-5.4 Pro", [.medium, .high, .xhigh], standard: .medium, isPrevious: true),
            Entry("gpt-5.3-codex", "GPT-5.3 Codex", lowToExtraHigh, isPrevious: true),
            Entry("gpt-5.2", "GPT-5.2", noneToExtraHigh, standard: .off, isPrevious: true),
            Entry("gpt-5.2-pro", "GPT-5.2 Pro", [.medium, .high, .xhigh], isPrevious: true),
            Entry("gpt-5.1", "GPT-5.1", [.off] + lowToHigh, standard: .off, isPrevious: true),
            Entry("gpt-4.1", "GPT-4.1", [], isPrevious: true),
            Entry("gpt-4.1-mini", "GPT-4.1 Mini", [], isPrevious: true),
            Entry("gpt-4.1-nano", "GPT-4.1 Nano", [], isPrevious: true),
            Entry("gpt-4o", "GPT-4o", [], isPrevious: true),
            Entry("gpt-4o-mini", "GPT-4o Mini", [], isPrevious: true),
        ]
    )

    /// The list only says whether a model thinks at all.
    static let gemini = ModelCatalog(
        backend: .geminiAPI, families: ["carbon", "neon", "helium", "flash-lite"],
        offline: [
            "gemini-4-carbon", "gemini-4-neon", "gemini-helium", "gemini-3.5-flash-lite", "gemini-4-hydrogen", "gemini-3.8-flash",
        ], [
            Entry("gemini-4-carbon", "Gemini Carbon", lowToHigh, standard: .medium, .mostCapable),
            Entry("gemini-4-neon", "Gemini Neon", lowToExtraHigh, standard: .high, .balanced),
            Entry("gemini-helium", "Gemini Helium", [.minimal] + lowToExtraHigh, standard: .high, .fastAndCheap),
            Entry("gemini-3.5-flash-lite", "Gemini 3.5 Flash-Lite", minimalToHigh, standard: .minimal, .fastest),
            Entry("gemini-4-hydrogen", "Gemini Hydrogen", lowToExtraHigh, standard: .high, isPrevious: true),
            Entry("gemini-3.8-flash", "Gemini 3.8 Flash", lowToHigh, standard: .medium, isPrevious: true),
            Entry("gemini-3.6-flash", "Gemini 3.6 Flash", minimalToHigh, standard: .medium, isPrevious: true),
            Entry("gemini-3.1-pro-preview", "Gemini 3.1 Pro Preview", lowToHigh, standard: .high, isPrevious: true),
            Entry("gemini-3.1-flash-lite", "Gemini 3.1 Flash-Lite", minimalToHigh, standard: .minimal, isPrevious: true),
            Entry("gemini-3-flash-preview", "Gemini 3 Flash Preview", minimalToHigh, standard: .high, isPrevious: true),
            Entry("gemini-3-pro-preview", "Gemini 3 Pro Preview", [.low, .high], standard: .high, isPrevious: true),
            // Its default is not to think, which the service has no level for.
            Entry("gemini-2.5-flash-lite", "Gemini 2.5 Flash-Lite", lowToHigh, isPrevious: true),
        ]
    )
}

extension AgentRequest {
    /// The two heaviest levels can spend tens of thousands of tokens before the first word, and those count towards
    /// the limit too.
    func outputLimit(thinking effort: ReasoningEffort?) -> Int {
        effort == .xhigh || effort == .max ? max(maxOutputTokens, 64_000) : maxOutputTokens
    }
}
