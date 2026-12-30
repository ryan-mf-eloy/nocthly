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
            (.panic, .n, [.control, .option, .command]),
            (.screenshot, .four, [.control, .option]),
            (.record, .five, [.control, .option]),
            (.quickNote, .m, [.control, .option]),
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
}
