import Foundation
import NocthlyCore

/// What the person pasted in the key field, which may bring more than the key: quotes, a line break, the name of the
/// variable it came from.
nonisolated struct PastedKey: Equatable, Sendable {
    let text: String

    init(_ raw: String) {
        let parts = raw.split { $0.isWhitespace || "\"'`=;,".contains($0) }.map(String.init)
        text = parts.first { Self.owner(of: $0) != nil } ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whose key it is, by the start that only their keys have. `nil` for one that could be anybody's.
    var owner: BackendID? { Self.owner(of: text) }

    /// Why it cannot be a key at all.
    var mistake: String? {
        if text.contains(where: \.isWhitespace) { return L("Isto não parece uma chave.", "This does not look like a key.") }
        // What the Claude app keeps for the subscription looks almost the same.
        if text.hasPrefix("sk-ant-oat") { return L("Este é o login da assinatura, não uma chave.", "This is the subscription's sign-in, not a key.") }
        return nil
    }

    /// Nobody types this much at once, so it can go on without another click.
    static func isPasted(from old: String, to new: String) -> Bool { new.count - old.count >= 20 }

    private static func owner(of key: String) -> BackendID? {
        let starts: [(String, BackendID)] = [
            ("sk-ant-", .anthropicAPI), ("sk-proj-", .openAIAPI), ("sk-svcacct-", .openAIAPI), ("AIza", .geminiAPI), ("AQ.", .geminiAPI),
        ]
        return starts.first { key.hasPrefix($0.0) }?.1
    }
}
