import Foundation
import NocthlyCore

/// Finds the values a service asks for in a pasted text, by their shape: one of them alone, all of them with their
/// names around, or the file the service lets people download.
nonisolated enum PastedValues {
    typealias Values = [CatalogEntry.Input.Kind: String]

    static func find(_ text: String, for inputs: [CatalogEntry.Input]) -> Values {
        let words = text.split { $0.isWhitespace || "\"',;=()<>{}".contains($0) }.map { $0.hasSuffix(":") ? $0.dropLast() : $0 }
        var values = inputs.reduce(into: Values()) { values, input in
            guard !input.pattern.isEmpty else { return }
            values[input.kind] = words.first { $0.range(of: "^(\(input.pattern))$", options: .regularExpression) != nil }.map(String.init)
        }
        // The names in the file say which is which, even when the shapes change.
        if let client = client(in: text) {
            values[.clientID] = client.id
            values[.clientSecret] = client.secret
        }
        return values.filter { value in inputs.contains { $0.kind == value.key } }
    }

    /// The text of a small file, such as the one Google lets people download.
    static func file(at url: URL) -> String? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 64_000 else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// A client made for a site cannot send the person back to an app on this Mac.
    static func isForSites(_ text: String) -> Bool { document(text)?["web"] != nil }

    private static func client(in text: String) -> (id: String, secret: String?)? {
        guard let root = document(text) else { return nil }
        let client = root["installed"] ?? root
        guard let id = client["client_id"]?.stringValue else { return nil }
        return (id, client["client_secret"]?.stringValue)
    }

    private static func document(_ text: String) -> JSONValue? {
        guard text.contains("{") else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }
}
