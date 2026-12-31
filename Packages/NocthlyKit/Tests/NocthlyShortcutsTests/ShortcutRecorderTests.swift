import AppKit
import KeyboardShortcuts
import NocthlyCore
import Testing
@testable import NocthlyShortcuts

@MainActor
@Suite("Shortcut recorder")
struct ShortcutRecorderTests {
    typealias Shortcut = KeyboardShortcuts.Shortcut

    private func decide(
        _ key: KeyboardShortcuts.Key, _ modifiers: NSEvent.ModifierFlags = [], owner: Hotkey? = nil, system: Bool = false
    ) -> ShortcutRules.Decision {
        ShortcutRules.decide(ShortcutPress(key, modifiers), owner: { _ in owner }, isTakenBySystem: { _ in system })
    }

    // MARK: - Rules

    @Test func acceptsCombinationsWithCommandOptionOrControl() {
        for modifiers: NSEvent.ModifierFlags in [.option, .control, [.command, .shift], [.control, .option, .command]] {
            #expect(decide(.k, modifiers) == .save(Shortcut(.k, modifiers: modifiers)))
        }
    }

    @Test func lettersAloneOrWithShiftAreForTyping() {
        #expect(decide(.k) == .reject(.needsModifier))
        #expect(decide(.k, .shift) == .reject(.needsModifier))
        #expect(decide(.space) == .reject(.needsModifier))
    }

    @Test func functionKeysStandAlone() {
        #expect(decide(.f5) == .save(Shortcut(.f5)))
        #expect(decide(.f5, .shift) == .save(Shortcut(.f5, modifiers: .shift)))
    }

    @Test func plainKeysThatControlTheRecorder() {
        #expect(decide(.escape) == .cancel)
        #expect(decide(.delete) == .remove)
        #expect(decide(.deleteForward) == .remove)
        #expect(decide(.tab) == .leave)
        #expect(decide(.tab, .shift) == .leave)
        #expect(decide(.escape, .option) == .save(Shortcut(.escape, modifiers: .option)))
    }

    @Test func refusesWhatIsTaken() {
        #expect(decide(.n, [.control, .option], owner: .toggle) == .reject(.usedByNocthly(keys: "⌃⌥N", .toggle)))
        #expect(decide(.n, [.control, .option], system: true) == .reject(.usedBySystem(keys: "⌃⌥N")))
        #expect(decide(.c, .command) == .reject(.usedByApps(keys: "⌘C")))
        #expect(decide(.h, .command) == .reject(.usedByApps(keys: "⌘H")))
        #expect(decide(.z, [.command, .shift]) == .reject(.usedByApps(keys: "⇧⌘Z")))
        #expect(decide(.h, [.command, .option]) == .reject(.usedByApps(keys: "⌥⌘H")))
        // macOS keeps these and its list does not have them.
        #expect(decide(.q, [.command, .control]) == .reject(.usedBySystem(keys: "⌃⌘Q")))
        for (key, modifiers) in [
            (.tab, .command), (.tab, [.command, .shift]), (.escape, [.command, .option]), (.q, [.command, .shift]), (.space, [.command, .control]),
        ] as [(KeyboardShortcuts.Key, NSEvent.ModifierFlags)] {
            guard case .reject(.usedBySystem) = decide(key, modifiers) else {
                Issue.record("\(key) \(modifiers)")
                continue
            }
        }
        #expect(decide(.c, [.command, .option]) == .save(Shortcut(.c, modifiers: [.command, .option])))
    }

    @Test func problemsNameTheKeysAndTheOtherShortcut() {
        #expect(ShortcutProblem.usedByNocthly(keys: "⌃⌥N", .toggle).message.contains(Hotkey.toggle.title))
        for problem in [ShortcutProblem.usedBySystem(keys: "⌘K"), .usedByApps(keys: "⌘K"), .usedByNocthly(keys: "⌘K", .panic)] {
            #expect(problem.message.contains("⌘K"))
        }
    }

    // MARK: - Writing

    @Test func capsFollowTheOrderOfMacOS() {
        #expect(ShortcutKeys.caps([.command, .shift, .option, .control]) == ["⌃", "⌥", "⇧", "⌘"])
        #expect(ShortcutKeys.caps(Shortcut(.n, modifiers: [.command, .control])) == ["⌃", "⌘", "N"])
        #expect(ShortcutKeys.caps(Shortcut(.f5)) == ["F5"])
        #expect([["⌥", "Espaço"], ["⌥", "Space"]].contains(ShortcutKeys.caps(Shortcut(.space, modifiers: .option))))
    }

    @Test func symbolsAreReadByName() {
        let spoken = ShortcutKeys.spoken(["⌃", "⌥", "N"])
        #expect(spoken == "Control Option N")
    }

    // MARK: - Recording

    @Test func savesAndTurnsTheGlobalShortcutsBackOn() {
        var enabled = true
        var backend = HotkeyStore.Backend.memory()
        backend.isEnabled = { enabled }
        backend.setEnabled = { enabled = $0 }
        let store = HotkeyStore(backend: backend)
        let recorder = ShortcutRecorderModel(hotkey: .toggle, store: store)
        var events: [NShortcutRecorder.Event] = []
        recorder.onEvent = { events.append($0) }

        recorder.start()
        #expect(recorder.isRecording)
        #expect(!enabled)
        recorder.hold([.control, .shift])
        #expect(recorder.held == ["⌃", "⇧"])
        #expect(recorder.press(ShortcutPress(.k, [.control, .shift])))

        #expect(!recorder.isRecording)
        #expect(recorder.held.isEmpty)
        #expect(enabled)
        #expect(store[.toggle] == Shortcut(.k, modifiers: [.control, .shift]))
        #expect(events == [.started, .stopped, .saved])
    }

    @Test func aConflictKeepsRecordingUntilAnotherCombinationWorks() {
        let store = HotkeyStore(backend: .memory(isTakenBySystem: { $0 == Shortcut(.space, modifiers: .command) }))
        let recorder = ShortcutRecorderModel(hotkey: .quickNote, store: store)
        recorder.start()

        #expect(recorder.press(ShortcutPress(.n, [.control, .option])))
        #expect(recorder.problem == .usedByNocthly(keys: "⌃⌥N", .toggle))
        #expect(recorder.isRecording)
        #expect(store.isDefault(.quickNote))

        #expect(recorder.press(ShortcutPress(.space, .command)))
        guard case .usedBySystem = recorder.problem else {
            Issue.record("Expected a system conflict, got \(String(describing: recorder.problem))")
            return
        }

        #expect(recorder.press(ShortcutPress(.j, [.control, .option])))
        #expect(recorder.problem == nil)
        #expect(!recorder.isRecording)
    }

    @Test func recordingTheSameCombinationAgainIsNotAConflict() {
        let store = HotkeyStore.inMemory()
        let recorder = ShortcutRecorderModel(hotkey: .toggle, store: store)
        recorder.start()
        #expect(recorder.press(ShortcutPress(.n, [.control, .option])))
        #expect(!recorder.isRecording)
        #expect(store.isDefault(.toggle))
    }

    @Test func escapeKeepsTheShortcutAndDeleteRemovesIt() {
        let store = HotkeyStore.inMemory()
        let recorder = ShortcutRecorderModel(hotkey: .toggle, store: store)
        recorder.start()
        #expect(recorder.press(ShortcutPress(.escape)))
        #expect(!recorder.isRecording)
        #expect(store.isDefault(.toggle))

        recorder.start()
        #expect(recorder.press(ShortcutPress(.delete)))
        #expect(store[.toggle] == nil)
        #expect(recorder.caps.isEmpty)
    }

    @Test func tabLeavesWithoutSwallowingTheKey() {
        let recorder = ShortcutRecorderModel(hotkey: .toggle, store: .inMemory())
        recorder.start()
        #expect(!recorder.press(ShortcutPress(.tab)))
        #expect(!recorder.isRecording)
    }

    @Test func onlyOneRecorderListensAtATime() {
        var enabled = true
        var backend = HotkeyStore.Backend.memory()
        backend.isEnabled = { enabled }
        backend.setEnabled = { enabled = $0 }
        let store = HotkeyStore(backend: backend)
        let first = ShortcutRecorderModel(hotkey: .toggle, store: store)
        let second = ShortcutRecorderModel(hotkey: .panic, store: store)

        first.start()
        second.start()
        #expect(!first.isRecording)
        #expect(second.isRecording)
        #expect(!enabled)
        first.stop()
        #expect(!enabled)
        second.stop()
        #expect(enabled)
    }
}
