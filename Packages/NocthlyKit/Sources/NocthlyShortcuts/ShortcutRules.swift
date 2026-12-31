import AppKit
import KeyboardShortcuts
import NocthlyCore

/// Why a combination cannot be used.
public nonisolated enum ShortcutProblem: Hashable, Sendable {
    /// Letters alone, or with Shift, are for typing.
    case needsModifier
    /// Copy, paste, quit and the like: a global shortcut would take them from every app.
    case usedByApps(keys: String)
    case usedBySystem(keys: String)
    case usedByNocthly(keys: String, Hotkey)

    public var message: String {
        switch self {
        case .needsModifier:
            L("Inclua ⌘, ⌥ ou ⌃ na combinação.", "Include ⌘, ⌥ or ⌃ in the combination.")
        case .usedByApps(let keys):
            L("Quase todo app usa \(keys). Junte mais uma tecla.", "Almost every app uses \(keys). Add one more key.")
        case .usedBySystem(let keys):
            L("O macOS já usa \(keys). Escolha outra combinação.", "macOS already uses \(keys). Choose another combination.")
        case .usedByNocthly(let keys, let hotkey):
            L("\(keys) já é o atalho de “\(hotkey.title)”.", "\(keys) is already the shortcut for “\(hotkey.title)”.")
        }
    }
}

/// A key pressed while a shortcut is being recorded.
struct ShortcutPress: Equatable {
    var key: KeyboardShortcuts.Key
    var modifiers: NSEvent.ModifierFlags

    init(_ key: KeyboardShortcuts.Key, _ modifiers: NSEvent.ModifierFlags = []) {
        self.key = key
        // Caps Lock, Fn and the keypad flag are not part of a shortcut.
        self.modifiers = modifiers.intersection([.control, .option, .shift, .command])
    }
}

/// What a recorder does with each key.
enum ShortcutRules {
    enum Decision: Equatable {
        case cancel
        case remove
        /// Tab: the keyboard goes on to the next control.
        case leave
        case save(KeyboardShortcuts.Shortcut)
        case reject(ShortcutProblem)
    }

    static func decide(
        _ press: ShortcutPress,
        owner: (KeyboardShortcuts.Shortcut) -> Hotkey?,
        isTakenBySystem: (KeyboardShortcuts.Shortcut) -> Bool
    ) -> Decision {
        if press.modifiers.isEmpty {
            switch press.key {
            case .escape: return .cancel
            case .delete, .deleteForward: return .remove
            case .tab: return .leave
            default: break
            }
        }
        if press.key == .tab, press.modifiers == .shift { return .leave }

        let needed: NSEvent.ModifierFlags = [.command, .option, .control]
        guard functionKeys.contains(press.key) || !press.modifiers.isDisjoint(with: needed) else {
            return .reject(.needsModifier)
        }
        let shortcut = KeyboardShortcuts.Shortcut(press.key, modifiers: press.modifiers)
        let keys = ShortcutKeys.caps(shortcut).joined()
        if let owner = owner(shortcut) { return .reject(.usedByNocthly(keys: keys, owner)) }
        if isTakenBySystem(shortcut) || isFixed(press) { return .reject(.usedBySystem(keys: keys)) }
        if isEveryday(press) { return .reject(.usedByApps(keys: keys)) }
        return .save(shortcut)
    }

    private static let functionKeys: Set<KeyboardShortcuts.Key> = [
        .f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12, .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20,
    ]

    /// What macOS keeps for itself and does not list among the shortcuts of System Settings, which are all it tells:
    /// switching apps, force quitting, logging out, locking the screen and the emoji.
    private static func isFixed(_ press: ShortcutPress) -> Bool {
        switch press.key {
        case .tab: press.modifiers == .command || press.modifiers == [.command, .shift]
        case .escape: press.modifiers == [.command, .option] || press.modifiers == [.command, .option, .shift]
        case .q: [[.command, .shift], [.command, .option, .shift], [.command, .control]].contains(press.modifiers)
        case .space: press.modifiers == [.command, .control]
        default: false
        }
    }

    /// The standard ones of the Human Interface Guidelines that a person would miss in every app.
    private static func isEveryday(_ press: ShortcutPress) -> Bool {
        switch press.modifiers {
        case .command: everydayKeys.contains(press.key)
        case [.command, .shift]: press.key == .z || press.key == .g || press.key == .s
        case [.command, .option]: press.key == .h
        default: false
        }
    }

    private static let everydayKeys: Set<KeyboardShortcuts.Key> = [
        .a, .c, .f, .g, .h, .m, .n, .o, .p, .q, .s, .t, .v, .w, .x, .z, .comma, .period, .backtick,
    ]
}

/// How a shortcut is written and read aloud.
enum ShortcutKeys {
    private static let modifiers: [(flag: NSEvent.ModifierFlags, symbol: String)] = [
        (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
    ]

    /// In the order macOS writes them.
    static func caps(_ flags: NSEvent.ModifierFlags) -> [String] {
        modifiers.filter { flags.contains($0.flag) }.map(\.symbol)
    }

    static func caps(_ shortcut: KeyboardShortcuts.Shortcut) -> [String] {
        caps(shortcut.modifiers) + [name(of: shortcut)]
    }

    private static func name(of shortcut: KeyboardShortcuts.Shortcut) -> String {
        guard shortcut.key != .space else { return L("Espaço", "Space") }
        let bare = shortcut.key.map { KeyboardShortcuts.Shortcut($0) } ?? shortcut
        return bare.description
    }

    static func spoken(_ caps: [String]) -> String {
        caps.map { cap in
            switch cap {
            case "⌃": "Control"
            case "⌥": "Option"
            case "⇧": "Shift"
            case "⌘": L("Comando", "Command")
            default: cap
            }
        }
        .joined(separator: " ")
    }
}
