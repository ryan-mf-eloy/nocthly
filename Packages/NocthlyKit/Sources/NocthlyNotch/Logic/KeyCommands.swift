import NocthlyCore

nonisolated struct KeyModifiers: OptionSet, Sendable {
    let rawValue: Int
    static let command = KeyModifiers(rawValue: 1 << 0)
    static let shift = KeyModifiers(rawValue: 1 << 1)
    static let option = KeyModifiers(rawValue: 1 << 2)
    static let control = KeyModifiers(rawValue: 1 << 3)
}

/// Keys the panel answers to by itself while it is open.
nonisolated enum NotchKeyCommand: Equatable, Sendable {
    case escape
    case tab(NotchRoute.Tab)
    case settings

    static let escapeKey: UInt16 = 53

    /// Virtual key codes of the number row, which types symbols on layouts such as AZERTY.
    private static let digitKeys: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8]

    /// - Parameter characters: typed characters, ignoring modifiers.
    init?(keyCode: UInt16, characters: String?, modifiers: KeyModifiers) {
        if keyCode == Self.escapeKey, modifiers.isEmpty {
            self = .escape
            return
        }
        guard modifiers == .command else { return nil }
        if characters == "," {
            self = .settings
            return
        }
        guard let digit = characters.flatMap({ Int($0) }) ?? Self.digitKeys[keyCode],
              NotchRoute.Tab.allCases.indices.contains(digit - 1) else { return nil }
        self = .tab(NotchRoute.Tab.allCases[digit - 1])
    }
}

/// Editing shortcuts normally provided by the Edit menu, which an app without a menu bar does not have.
nonisolated enum EditingCommand: Equatable, Sendable {
    case cut, copy, paste, pasteAsPlainText, selectAll, undo, redo

    init?(characters: String?, modifiers: KeyModifiers) {
        switch (characters?.lowercased(), modifiers) {
        case ("x", .command): self = .cut
        case ("c", .command): self = .copy
        case ("v", .command): self = .paste
        case ("v", [.command, .option, .shift]): self = .pasteAsPlainText
        case ("a", .command): self = .selectAll
        case ("z", .command): self = .undo
        case ("z", [.command, .shift]): self = .redo
        default: return nil
        }
    }
}
