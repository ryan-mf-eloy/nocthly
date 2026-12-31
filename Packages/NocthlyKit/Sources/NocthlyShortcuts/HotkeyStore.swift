import AppKit
import KeyboardShortcuts
import NocthlyCore
import Observation

/// The shortcuts in use. Every change goes through here, so all the screens that show one follow it.
@Observable
public final class HotkeyStore {
    public typealias Shortcut = KeyboardShortcuts.Shortcut

    /// Where the shortcuts live and how the system treats them.
    struct Backend {
        var read: (Hotkey) -> Shortcut?
        var write: (Shortcut?, Hotkey) -> Void
        var isEnabled: () -> Bool
        var setEnabled: (Bool) -> Void
        var isTakenBySystem: (Shortcut) -> Bool
        var events: (Hotkey) -> AsyncStream<KeyboardShortcuts.EventType>
    }

    public static let shared = HotkeyStore(backend: .system)

    private var shortcuts: [Hotkey: Shortcut] = [:]
    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private weak var recorder: ShortcutRecorderModel?
    @ObservationIgnored private var wasEnabled = true
    @ObservationIgnored private var rehearsals: [Hotkey: Int] = [:]

    init(backend: Backend) {
        self.backend = backend
        for hotkey in Hotkey.allCases { shortcuts[hotkey] = backend.read(hotkey) }
        settleNewcomers()
    }

    /// The default of a shortcut that a new version brings may be what the person already uses for another one. They keep
    /// theirs: with both, one press would do two things.
    private func settleNewcomers() {
        for hotkey in Hotkey.allCases where isDefault(hotkey) {
            if let shortcut = shortcuts[hotkey], owner(of: shortcut, besides: hotkey) != nil { set(nil, for: hotkey) }
        }
    }

    /// Starts from the default shortcuts and never touches the real ones. For snapshots and tests.
    public static func inMemory() -> HotkeyStore { HotkeyStore(backend: .memory()) }

    // MARK: - Reading

    public subscript(hotkey: Hotkey) -> Shortcut? { shortcuts[hotkey] }

    /// One entry per key, ready to be drawn as caps: ["⌃", "⌥", "N"]. Empty without a shortcut.
    public func keys(for hotkey: Hotkey) -> [String] {
        shortcuts[hotkey].map(ShortcutKeys.caps) ?? []
    }

    public func isDefault(_ hotkey: Hotkey) -> Bool { shortcuts[hotkey] == hotkey.name.initialShortcut }

    // MARK: - Changing

    /// `nil` removes the shortcut.
    public func set(_ shortcut: Shortcut?, for hotkey: Hotkey) {
        backend.write(shortcut, hotkey)
        shortcuts[hotkey] = shortcut
    }

    /// Back to the default, even if the person had removed it. A shortcut that took the default meanwhile keeps it.
    public func reset(_ hotkey: Hotkey) {
        let initial = hotkey.name.initialShortcut
        if let initial, let owner = owner(of: initial, besides: hotkey) { set(nil, for: owner) }
        set(initial, for: hotkey)
    }

    public func resetAll() {
        for hotkey in Hotkey.allCases { set(hotkey.name.initialShortcut, for: hotkey) }
    }

    // MARK: - Checking

    func owner(of shortcut: Shortcut, besides hotkey: Hotkey) -> Hotkey? {
        Hotkey.allCases.first { $0 != hotkey && shortcuts[$0] == shortcut }
    }

    func isTakenBySystem(_ shortcut: Shortcut) -> Bool { backend.isTakenBySystem(shortcut) }

    // MARK: - Recording

    /// Global shortcuts stay off meanwhile: the system would keep the keys for itself.
    func beginRecording(_ new: ShortcutRecorderModel) {
        guard recorder !== new else { return }
        if let recorder { recorder.stop() }
        recorder = new
        wasEnabled = backend.isEnabled()
        backend.setEnabled(false)
    }

    func endRecording(_ old: ShortcutRecorderModel) {
        guard recorder === old else { return }
        recorder = nil
        backend.setEnabled(wasEnabled)
    }

    // MARK: - Rehearsing

    /// Calls `onPress` each time the real global shortcut is pressed, instead of what it usually does.
    /// Runs until the task is cancelled.
    public func rehearse(_ hotkey: Hotkey, onPress: () -> Void) async {
        rehearsals[hotkey, default: 0] += 1
        defer { rehearsals[hotkey, default: 1] -= 1 }
        for await event in backend.events(hotkey) where event == .keyDown { onPress() }
    }

    func isRehearsing(_ hotkey: Hotkey) -> Bool { rehearsals[hotkey, default: 0] > 0 }
}

extension HotkeyStore.Backend {
    static var system: Self {
        Self(
            read: { KeyboardShortcuts.getShortcut(for: $0.name) },
            write: { KeyboardShortcuts.setShortcut($0, for: $1.name) },
            isEnabled: { KeyboardShortcuts.isEnabled },
            setEnabled: { KeyboardShortcuts.isEnabled = $0 },
            isTakenBySystem: { $0.isTakenBySystem },
            events: { KeyboardShortcuts.events(for: $0.name) }
        )
    }

    static func memory(
        isTakenBySystem: @escaping (HotkeyStore.Shortcut) -> Bool = { _ in false },
        events: @escaping (Hotkey) -> AsyncStream<KeyboardShortcuts.EventType> = { _ in AsyncStream { _ in } }
    ) -> Self {
        var isEnabled = true
        return Self(
            read: { $0.name.initialShortcut }, write: { _, _ in }, isEnabled: { isEnabled }, setEnabled: { isEnabled = $0 },
            isTakenBySystem: isTakenBySystem, events: events
        )
    }
}
