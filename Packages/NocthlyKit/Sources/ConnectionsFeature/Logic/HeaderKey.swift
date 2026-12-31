import Foundation

/// The key of a server and the other headers it wants, as they are kept together: the key in the first line, then a
/// line such as `X-Team: 7` for each of the others.
nonisolated struct HeaderKey: Equatable {
    var key = ""
    var others: [String] = []

    init(key: String = "", others: [String] = []) {
        self.key = key
        self.others = others
    }

    init(_ secret: String?) {
        let lines = (secret ?? "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        key = lines.first ?? ""
        others = Array(lines.dropFirst())
    }

    var secret: String { ([key.trimmingCharacters(in: .whitespacesAndNewlines)] + others).joined(separator: "\n") }
}
