import Foundation

/// Whether a text is cramped beside the list: a table with several columns, or long lines of code. Words just wrap.
nonisolated enum NoteShape {
    private static let columns = 3
    private static let codeLength = 48

    static func needsWidth(_ text: String) -> Bool {
        var isCode = false
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                isCode.toggle()
            } else if isCode {
                if line.count > codeLength { return true }
            } else if line.first == "|", line.count(where: { $0 == "|" }) > columns {
                return true
            }
        }
        return false
    }
}
