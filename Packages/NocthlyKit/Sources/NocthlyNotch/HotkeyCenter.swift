import KeyboardShortcuts
import NocthlyCore

/// Global shortcuts. The raw value is also the name the shortcut is stored under, so it must not change.
public nonisolated enum Hotkey: String, CaseIterable, Sendable {
    case toggle, panic, screenshot, record, quickNote

    /// What the settings screen binds its recorder to.
    public var name: KeyboardShortcuts.Name {
        switch self {
        case .toggle: .toggle
        case .panic: .panic
        case .screenshot: .screenshot
        case .record: .record
        case .quickNote: .quickNote
        }
    }

    public var title: String {
        switch self {
        case .toggle: L("Abrir ou fechar o Nocthly", "Open or close Nocthly")
        case .panic: L("Esconder tudo na hora", "Hide everything at once")
        case .screenshot: L("Capturar uma área", "Capture an area")
        case .record: L("Gravar a tela", "Record the screen")
        case .quickNote: L("Nota rápida", "Quick note")
        }
    }
}

public nonisolated extension KeyboardShortcuts.Name {
    static let toggle = Self("toggle", initial: .init(.n, modifiers: [.control, .option]))
    static let panic = Self("panic", initial: .init(.n, modifiers: [.control, .option, .command]))
    static let screenshot = Self("screenshot", initial: .init(.four, modifiers: [.control, .option]))
    static let record = Self("record", initial: .init(.five, modifiers: [.control, .option]))
    static let quickNote = Self("quickNote", initial: .init(.m, modifiers: [.control, .option]))
}

/// Connects the global shortcuts to what they do. They work with any app in front and need no permission.
public final class HotkeyCenter {
    public init() {}

    /// Runs `action` when the shortcut is pressed. Replaces a previous action.
    public func on(_ hotkey: Hotkey, perform action: @escaping () -> Void) {
        KeyboardShortcuts.removeHandler(for: hotkey.name)
        KeyboardShortcuts.onKeyDown(for: hotkey.name, action: action)
    }

    /// Goes back to the default shortcut, even if the person had removed it.
    public func reset(_ hotkey: Hotkey) { KeyboardShortcuts.reset(hotkey.name) }

    public func resetAll() { KeyboardShortcuts.reset(Hotkey.allCases.map(\.name)) }

    /// Turns every shortcut off or on again, e.g. while the first run asks for a new one.
    public var isEnabled: Bool {
        get { KeyboardShortcuts.isEnabled }
        set { KeyboardShortcuts.isEnabled = newValue }
    }

    public func stop() {
        for hotkey in Hotkey.allCases { KeyboardShortcuts.removeHandler(for: hotkey.name) }
    }
}
