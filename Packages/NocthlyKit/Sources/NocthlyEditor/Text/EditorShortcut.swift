import Foundation

/// The key equivalents of the editor. The app has no menu bar to provide them.
nonisolated enum EditorShortcut: Hashable, Sendable {
    struct Modifiers: OptionSet, Hashable, Sendable {
        var rawValue: Int
        static let command = Modifiers(rawValue: 1)
        static let shift = Modifiers(rawValue: 2)
        static let option = Modifiers(rawValue: 4)
        static let control = Modifiers(rawValue: 8)
    }

    case format(EditorCommand)
    case cut, copy, paste, pasteAsPlainText, selectAll, undo, redo
    case findNext, findPrevious
    /// Command-Return: checks the task or opens the link at the caret.
    case activate

    /// - Parameter characters: what the key types with the modifiers ignored.
    init?(characters: String?, modifiers: Modifiers) {
        switch (characters?.lowercased(), modifiers) {
        case ("x", .command): self = .cut
        case ("c", .command): self = .copy
        case ("v", .command): self = .paste
        case ("v", [.command, .shift]), ("v", [.command, .option, .shift]): self = .pasteAsPlainText
        case ("a", .command): self = .selectAll
        case ("z", .command): self = .undo
        case ("z", [.command, .shift]): self = .redo
        case ("b", .command): self = .format(.bold)
        case ("i", .command): self = .format(.italic)
        case ("e", .command): self = .format(.code)
        case ("k", .command): self = .format(.link)
        case ("x", [.command, .shift]): self = .format(.strikethrough)
        case ("l", [.command, .shift]): self = .format(.taskList)
        case ("f", .command): self = .format(.find)
        case ("g", .command): self = .findNext
        case ("g", [.command, .shift]): self = .findPrevious
        case ("\r", .command), ("\u{3}", .command): self = .activate
        default: return nil
        }
    }

    /// Works in a view that cannot be edited.
    var isReadOnly: Bool {
        switch self {
        case .copy, .selectAll, .findNext, .findPrevious, .format(.find): true
        default: false
        }
    }
}
