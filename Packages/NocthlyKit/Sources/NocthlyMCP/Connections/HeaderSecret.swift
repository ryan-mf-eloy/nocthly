import Foundation

/// What the keychain holds for a connection that signs in with headers: the key in the first line, then a line such as
/// `X-Team: 7` for each other header the server wants. A header has no line breaks, so a key alone is still just a key.
struct HeaderSecret: Equatable, Sendable {
    var key: String
    var others: [String]

    init(key: String, others: [String] = []) {
        self.key = key
        self.others = others
    }

    init(_ text: String) {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        key = lines.first ?? ""
        others = lines.dropFirst().filter { !$0.isEmpty }
    }

    var text: String { ([key] + others).joined(separator: "\n") }

    /// The transport writes these for each request, and another value would break it or send it elsewhere.
    private static let reserved: Set<String> = [
        "accept", "connection", "content-encoding", "content-length", "content-type", "host", "last-event-id", "mcp-protocol-version",
        "mcp-session-id", "transfer-encoding",
    ]

    var headers: [(name: String, value: String)] {
        others.compactMap { line in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard ConnectionRules.isHeaderName(name), !Self.reserved.contains(name.lowercased()), !value.isEmpty else { return nil }
            return (name, value)
        }
    }
}
