import Foundation
import NocthlyCore

/// The models of Claude Code: how to ask for them, how to read the answer, and what to offer without one.
enum ClaudeModels {
    private static let id = "nocthly-models"

    /// The first line the official SDKs send. Its answer has the account's models.
    static var question: String {
        let message: JSONValue = [
            "type": "control_request", "request_id": .string(id), "request": ["subtype": "initialize", "hooks": nil],
        ]
        return message.jsonString
    }

    static func answer(in message: JSONValue) -> JSONValue? {
        guard message["type"] == "control_response", let response = message["response"], response["request_id"] == .string(id)
        else { return nil }
        return response
    }

    /// Nil when Claude Code refused to answer or has no models to offer.
    static func read(_ answer: JSONValue) -> [ModelInfo]? {
        guard answer["subtype"] == "success" else { return nil }
        let entries = answer["response"]?["models"]?.arrayValue ?? []
        var seen: Set<String> = []
        let models = entries.compactMap { entry -> (id: String, info: ModelInfo)? in
            guard let value = entry["value"]?.stringValue, !value.isEmpty, !shortcuts.contains(value), !value.contains("[")
            else { return nil }
            let full = fullID(entry) ?? value
            // An alias and the full id of the same model may both be there.
            guard seen.insert(full).inserted else { return nil }
            return (full, model(value, entry))
        }
        guard !models.isEmpty else { return nil }
        var standard = account
        if let entry = entries.first(where: { $0["value"] == "default" }) {
            let info = model("", entry)
            standard.detail = fullID(entry) == nil ? nil : info.name
            standard.efforts = info.efforts
            standard.defaultEffort = info.defaultEffort
        }
        return [standard] + ModelCatalog.anthropic.arranged(models)
    }

    /// The person's default, a mix of two models, and variants with a longer context.
    private static let shortcuts = ["default", "best", "opusplan"]

    /// The model behind an alias. Older versions do not say.
    private static func fullID(_ entry: JSONValue) -> String? {
        entry["resolvedModel"]?.stringValue.map { String($0.prefix { $0 != "[" }) }
    }

    private static func model(_ value: String, _ entry: JSONValue) -> ModelInfo {
        let full = fullID(entry), known = full.flatMap { ModelCatalog.anthropic[$0] }
        let family = families.first { $0.ref.model == value }
        let levels = (entry["supportedEffortLevels"]?.arrayValue ?? []).compactMap(\.stringValue)
        return ModelInfo(
            ref: ModelRef(backend: .claudeCLI, model: value),
            name: known?.name ?? full.flatMap(name) ?? family?.name ?? entry["displayName"]?.stringValue ?? value,
            detail: known.map { $0.strength?.text } ?? family?.detail,
            efforts: entry["supportsEffort"] == true ? ReasoningEffort.known.filter { levels.contains($0.rawValue) } : [],
            defaultEffort: full.map(standardEffort) ?? family?.defaultEffort, isPrevious: known?.isPrevious ?? false
        )
    }

    /// "claude-opus-5-7" → "Claude Opus 5.7", for a model newer than this version of Nocthly.
    private static func name(_ id: String) -> String? {
        guard let match = ModelCatalog.undated(id).wholeMatch(of: /claude-([a-z]+)-(\d+(?:-\d+)*)/) else { return nil }
        return "Claude \(match.1.capitalized) \(match.2.replacing("-", with: "."))"
    }

    // MARK: Without a list

    private static var account: ModelInfo {
        ModelInfo(ref: ModelRef(backend: .claudeCLI, model: ""), name: L("Padrão da sua conta", "Your account's default"))
    }

    /// These names always point to the latest version of each family.
    static var families: [ModelInfo] {
        [account] + ModelCatalog.anthropic.offlineModels.filter { !$0.isPrevious }.compactMap { info in
            let family = info.ref.model.split(separator: "-")[1]
            return ModelInfo(
                ref: ModelRef(backend: .claudeCLI, model: String(family)), name: "Claude \(family.capitalized)", detail: info.detail,
                efforts: info.efforts, defaultEffort: standardEffort(info.ref.model)
            )
        }
    }

    /// What is known about a model before Claude Code was asked for its list.
    static func info(_ model: String) -> ModelInfo? {
        if model.isEmpty {
            // Which model it is depends on the account, but a level could only be chosen for it from a list, and
            // Claude Code lowers one the model does not have.
            var account = account
            account.efforts = [.low, .medium, .high, .xhigh, .max]
            return account
        }
        return families.first { $0.ref.model == model } ?? ModelCatalog.anthropic.info(model)
    }

    /// Claude Code's own defaults, which are not always the API's.
    private static func standardEffort(_ id: String) -> ReasoningEffort? {
        switch ModelCatalog.undated(id) {
        case "claude-fable-5-2", "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5": .medium
        case "claude-opus-4-7": .xhigh
        default: ModelCatalog.anthropic[id].flatMap { $0.efforts.isEmpty ? nil : .high }
        }
    }
}
