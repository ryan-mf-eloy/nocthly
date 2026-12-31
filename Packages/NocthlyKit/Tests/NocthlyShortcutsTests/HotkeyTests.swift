import AppKit
import KeyboardShortcuts
import Testing
@testable import NocthlyShortcuts

@MainActor
@Suite("Hotkeys")
struct HotkeyTests {
    @Test func defaults() {
        let expected: [(Hotkey, KeyboardShortcuts.Key, NSEvent.ModifierFlags)] = [
            (.toggle, .n, [.control, .option]),
            (.ask, .p, [.control, .option]),
            (.quickNote, .m, [.control, .option]),
            (.screenshot, .four, [.control, .option]),
            (.record, .five, [.control, .option]),
            (.clipboard, .v, [.control, .option]),
            (.player, .k, [.control, .option]),
            (.panic, .n, [.control, .option, .command]),
        ]
        #expect(expected.map(\.0) == Hotkey.allCases)
        for (hotkey, key, modifiers) in expected {
            #expect(hotkey.name.rawValue == hotkey.rawValue)
            #expect(hotkey.name.initialShortcut?.key == key)
            #expect(hotkey.name.initialShortcut?.modifiers == modifiers)
            #expect(!hotkey.title.isEmpty)
        }
    }

    @Test func noTwoShortcutsAreTheSame() {
        #expect(Set(Hotkey.allCases.compactMap(\.name.initialShortcut)).count == Hotkey.allCases.count)
    }

    @Test func resettingTakesTheDefaultBackFromTheShortcutThatGotIt() {
        let store = HotkeyStore.inMemory()
        let initial = Hotkey.toggle.name.initialShortcut
        store.set(nil, for: .toggle)
        store.set(initial, for: .panic)

        store.reset(.toggle)

        #expect(store[.toggle] == initial)
        #expect(store[.panic] == nil)
        #expect(store.isDefault(.toggle))
        #expect(!store.isDefault(.panic))
    }

    @Test func aShortcutThePersonChoseSurvivesTheDefaultOfANewOne() {
        // They had moved "Ask" to the keys that this version gives to the player.
        var stored: [Hotkey: HotkeyStore.Shortcut] = [:]
        for hotkey in Hotkey.allCases { stored[hotkey] = hotkey.name.initialShortcut }
        let chosen = Hotkey.player.name.initialShortcut
        stored[.ask] = chosen
        var backend = HotkeyStore.Backend.memory()
        backend.read = { stored[$0] }
        backend.write = { stored[$1] = $0 }

        let store = HotkeyStore(backend: backend)

        #expect(store[.ask] == chosen)
        #expect(store[.player] == nil)
        #expect(stored[.player] == nil)
        #expect(Hotkey.allCases.filter { stored[$0] == nil } == [.player])
    }

    @Test func resettingAllRestoresEveryDefault() {
        let store = HotkeyStore.inMemory()
        for hotkey in Hotkey.allCases { store.set(nil, for: hotkey) }
        store.resetAll()
        #expect(Hotkey.allCases.allSatisfy { store.isDefault($0) })
    }

    @Test func rehearsingReportsPressesAndEndsWithTheTask() async {
        let (events, continuation) = AsyncStream.makeStream(of: KeyboardShortcuts.EventType.self)
        let store = HotkeyStore(backend: .memory(events: { _ in events }))
        #expect(!store.isRehearsing(.toggle))

        let (presses, pressed) = AsyncStream.makeStream(of: Void.self)
        let task = Task { await store.rehearse(.toggle) { pressed.yield() } }
        continuation.yield(.keyDown)
        continuation.yield(.keyUp)
        var iterator = presses.makeAsyncIterator()
        await iterator.next()
        #expect(store.isRehearsing(.toggle))
        #expect(!store.isRehearsing(.panic))

        task.cancel()
        await task.value
        #expect(!store.isRehearsing(.toggle))
    }
}
