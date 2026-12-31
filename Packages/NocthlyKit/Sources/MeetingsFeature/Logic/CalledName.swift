import Foundation
import NocthlyCore

/// Where the person's name is in what the others say, to light it up.
nonisolated enum CalledName {
    /// What the person may be called: the first name, and what was added in the settings.
    static func names(in settings: AppSettings) -> [String] {
        let first = settings.general.userName.split(whereSeparator: \.isWhitespace).first.map(String.init)
        return ([first].compactMap(\.self) + settings.general.userAliases).filter { $0.count > 1 }
    }

    /// Whole words only: "Ana" is not in "banana".
    static func ranges(of names: [String], in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for name in names {
            var start = text.startIndex
            while let range = text.range(of: name, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex), !range.isEmpty {
                start = range.upperBound
                let isWord = !(range.lowerBound > text.startIndex && text[text.index(before: range.lowerBound)].isLetter)
                    && !(range.upperBound < text.endIndex && text[range.upperBound].isLetter)
                if isWord, !found.contains(where: { $0.overlaps(range) }) { found.append(range) }
            }
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }
    }
}
