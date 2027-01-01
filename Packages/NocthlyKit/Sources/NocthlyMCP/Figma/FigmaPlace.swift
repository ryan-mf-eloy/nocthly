import Foundation
import NocthlyCore

/// A file of Figma, and maybe one thing in it, from an address as the browser shows it or from the bare key.
struct FigmaPlace: Equatable {
    var file: String
    var node: String?

    init?(_ text: String, node: String? = nil) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var inside: String?
        if let parts = URLComponents(string: text), let host = parts.host?.lowercased() {
            guard host == "figma.com" || host.hasSuffix(".figma.com") else { return nil }
            let path = parts.path.split(separator: "/").map(String.init)
            guard path.count >= 2, ["design", "file", "board", "slides", "proto", "make", "buzz", "site", "deck"].contains(path[0]) else { return nil }
            // A branch is a file of its own.
            file = path.count >= 4 && path[2] == "branch" ? path[3] : path[1]
            inside = parts.queryItems?.first { $0.name == "node-id" }?.value
        } else {
            file = text
        }
        guard !file.isEmpty, file.count <= 128, file.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        guard let given = (node?.isEmpty == false ? node : nil) ?? inside else { return }
        // `1-2` in an address is `1:2` everywhere else.
        let id = given.contains(":") ? given : given.replacingOccurrences(of: "-", with: ":")
        guard id.count <= 200, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ":;-".contains($0)) }) else { return nil }
        self.node = id
    }

    static func page(file: String, node: String? = nil) -> String {
        "https://www.figma.com/design/\(file)" + (node.map { "?node-id=\($0.replacingOccurrences(of: ":", with: "-"))" } ?? "")
    }
}
