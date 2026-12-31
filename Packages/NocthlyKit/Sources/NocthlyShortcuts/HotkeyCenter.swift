import KeyboardShortcuts
import NocthlyCore

/// Global shortcuts. The raw value is also the name the shortcut is stored under, so it must not change.
public nonisolated enum Hotkey: String, CaseIterable, Sendable {
    case toggle, ask, quickNote, screenshot, record, clipboard, player, panic

    /// The name the shortcut is stored under. To read or change it, use `HotkeyStore`.
    public var name: KeyboardShortcuts.Name {
        switch self {
        case .toggle: .toggle
        case .ask: .ask
        case .panic: .panic
        case .screenshot: .screenshot
        case .record: .record
        case .quickNote: .quickNote
        case .clipboard: .clipboard
        case .player: .player
        }
    }

    public var title: String {
        switch self {
        case .toggle: L("Abrir ou fechar", "Open or close")
        case .ask: L("Perguntar", "Ask")
        case .panic: L("Esconder tudo na hora", "Hide everything at once")
        case .screenshot: L("Capturar uma área", "Capture an area")
        case .record: L("Gravar a tela", "Record the screen")
        case .quickNote: L("Nota rápida", "Quick note")
        case .clipboard: L("Copiados", "Clipboard")
        case .player: L("Tocando agora", "Now playing")
        }
    }
}

public nonisolated extension KeyboardShortcuts.Name {
    static let toggle = Self("toggle", initial: .init(.n, modifiers: [.control, .option]))
    static let ask = Self("ask", initial: .init(.p, modifiers: [.control, .option]))
    static let panic = Self("panic", initial: .init(.n, modifiers: [.control, .option, .command]))
    static let screenshot = Self("screenshot", initial: .init(.four, modifiers: [.control, .option]))
    static let record = Self("record", initial: .init(.five, modifiers: [.control, .option]))
    static let quickNote = Self("quickNote", initial: .init(.m, modifiers: [.control, .option]))
    static let clipboard = Self("clipboard", initial: .init(.v, modifiers: [.control, .option]))
    static let player = Self("player", initial: .init(.k, modifiers: [.control, .option]))
}

/// Connects the global shortcuts to what they do. They work with any app in front and need no permission.
public final class HotkeyCenter {
    private let store: HotkeyStore

    public init() { store = .shared }

    init(store: HotkeyStore) { self.store = store }

    /// Runs `action` when the shortcut is pressed. Replaces a previous action.
    ///
    /// Nothing runs while a screen rehearses the shortcut, so the first run can test it without closing the panel.
    public func on(_ hotkey: Hotkey, perform action: @escaping () -> Void) {
        KeyboardShortcuts.removeHandler(for: hotkey.name)
        KeyboardShortcuts.onKeyDown(for: hotkey.name) { [store] in
            if !store.isRehearsing(hotkey) { action() }
        }
    }

    /// Goes back to the default shortcut, even if the person had removed it.
    public func reset(_ hotkey: Hotkey) { store.reset(hotkey) }

    public func resetAll() { store.resetAll() }

    /// Turns every shortcut off or on again.
    public var isEnabled: Bool {
        get { KeyboardShortcuts.isEnabled }
        set { KeyboardShortcuts.isEnabled = newValue }
    }

    public func stop() {
        for hotkey in Hotkey.allCases { KeyboardShortcuts.removeHandler(for: hotkey.name) }
    }
}
