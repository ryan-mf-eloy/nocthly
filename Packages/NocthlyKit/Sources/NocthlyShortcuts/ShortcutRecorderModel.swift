import AppKit
import Observation

/// One recorder: waits for a combination, checks it and saves it.
@Observable
final class ShortcutRecorderModel {
    let hotkey: Hotkey
    private(set) var isRecording = false
    /// Modifiers held down right now, as caps.
    private(set) var held: [String] = []
    private(set) var problem: ShortcutProblem?
    @ObservationIgnored let store: HotkeyStore
    /// Drawn for a snapshot: never listens.
    @ObservationIgnored let isFrozen: Bool
    @ObservationIgnored var onEvent: ((NShortcutRecorder.Event) -> Void)?

    init(hotkey: Hotkey, store: HotkeyStore) {
        self.hotkey = hotkey
        self.store = store
        isFrozen = false
    }

    /// Frozen in one state, for snapshots.
    init(hotkey: Hotkey, store: HotkeyStore, preview: NShortcutRecorder.Preview) {
        self.hotkey = hotkey
        self.store = store
        isFrozen = true
        isRecording = true
        switch preview {
        case .recording(let held): self.held = held
        case .rejected(let problem): self.problem = problem
        }
    }

    var caps: [String] { store.keys(for: hotkey) }

    func start() {
        guard !isRecording else { return }
        store.beginRecording(self)
        held = []
        problem = nil
        isRecording = true
        onEvent?(.started)
    }

    /// Ends without changing the shortcut. Safe to call at any time.
    func stop() {
        guard isRecording, !isFrozen else { return }
        isRecording = false
        held = []
        problem = nil
        store.endRecording(self)
        onEvent?(.stopped)
    }

    func hold(_ modifiers: NSEvent.ModifierFlags) {
        guard isRecording else { return }
        let caps = ShortcutKeys.caps(modifiers)
        if caps != held { held = caps }
    }

    /// - Returns: whether the key was used here. Tab is not, so it can move the focus.
    func press(_ press: ShortcutPress) -> Bool {
        guard isRecording else { return false }
        let decision = ShortcutRules.decide(
            press,
            owner: { [store, hotkey] in store.owner(of: $0, besides: hotkey) },
            isTakenBySystem: { [store] in store.isTakenBySystem($0) }
        )
        switch decision {
        case .cancel:
            stop()
        case .leave:
            stop()
            return false
        case .remove:
            remove()
        case .save(let shortcut):
            store.set(shortcut, for: hotkey)
            stop()
            onEvent?(.saved)
        case .reject(let problem):
            self.problem = problem
            onEvent?(.rejected(problem))
        }
        return true
    }

    func remove() {
        store.set(nil, for: hotkey)
        stop()
        onEvent?(.removed)
    }

    func reset() {
        store.reset(hotkey)
        stop()
        onEvent?(.saved)
    }
}
