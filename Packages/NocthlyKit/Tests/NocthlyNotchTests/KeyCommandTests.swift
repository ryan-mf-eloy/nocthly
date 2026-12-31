import NocthlyCore
import Testing
@testable import NocthlyNotch

@Suite("Keys")
struct KeyCommandTests {
    @Test func escapeOnlyByItself() {
        #expect(NotchKeyCommand(keyCode: 53, characters: "\u{1b}", modifiers: []) == .escape)
        #expect(NotchKeyCommand(keyCode: 53, characters: "\u{1b}", modifiers: .command) == nil)
    }

    @Test func commandDigitsFollowTheOrderOfTheTabs() {
        for (index, tab) in NotchRoute.Tab.allCases.enumerated() {
            #expect(NotchKeyCommand(keyCode: 0, characters: "\(index + 1)", modifiers: .command) == .tab(tab))
        }
        #expect(NotchKeyCommand(keyCode: 0, characters: "9", modifiers: .command) == nil)
        #expect(NotchKeyCommand(keyCode: 0, characters: "0", modifiers: .command) == nil)
        #expect(NotchKeyCommand(keyCode: 18, characters: "1", modifiers: []) == nil)
        #expect(NotchKeyCommand(keyCode: 18, characters: "1", modifiers: [.command, .shift]) == nil)
    }

    @Test func numberRowWorksWhereItTypesSymbols() {
        // French layout: the key of the 1 types "&".
        #expect(NotchKeyCommand(keyCode: 18, characters: "&", modifiers: .command) == .tab(.home))
        #expect(NotchKeyCommand(keyCode: 28, characters: "_", modifiers: .command) == .tab(.settings))
    }

    @Test func commandCommaOpensSettings() {
        #expect(NotchKeyCommand(keyCode: 43, characters: ",", modifiers: .command) == .settings)
        #expect(NotchKeyCommand(keyCode: 43, characters: ",", modifiers: []) == nil)
        #expect(NotchKeyCommand(keyCode: 0, characters: "a", modifiers: .command) == nil)
    }

    @Test(arguments: [
        ("x", KeyModifiers.command, EditingCommand.cut), ("c", .command, .copy), ("v", .command, .paste),
        ("V", [.command, .shift, .option], .pasteAsPlainText), ("a", .command, .selectAll),
        ("z", .command, .undo), ("Z", [.command, .shift], .redo),
    ] as [(String, KeyModifiers, EditingCommand)])
    func editingWorksWithoutAnEditMenu(characters: String, modifiers: KeyModifiers, expected: EditingCommand) {
        #expect(EditingCommand(characters: characters, modifiers: modifiers) == expected)
    }

    @Test func plainTypingIsNotACommand() {
        #expect(EditingCommand(characters: "c", modifiers: []) == nil)
        #expect(EditingCommand(characters: "c", modifiers: [.command, .control]) == nil)
        #expect(EditingCommand(characters: nil, modifiers: .command) == nil)
    }
}
