import Foundation
import Testing
@testable import NocthlyDesign

struct MenuNavigatorTests {
    /// Outside `#expect`, which cannot call a mutating method.
    private func check(_ menu: inout MenuNavigator, types text: String, at time: TimeInterval, _ isSearch: Bool) {
        let result = menu.type(text, at: time)
        #expect(result == isSearch)
    }

    /// Header, Apple, Banana (disabled), separator, Água, Avocado.
    let entries = [
        MenuNavigator.Entry(title: "Fruit", isSelectable: false),
        .init(title: "Apple", isSelectable: true),
        .init(title: "Banana", isSelectable: false),
        .init(title: "", isSelectable: false),
        .init(title: "Água", isSelectable: true),
        .init(title: "Avocado", isSelectable: true),
    ]

    @Test func arrowsSkipWhatCannotBeChosenAndWrap() {
        var menu = MenuNavigator(entries: entries)
        #expect(menu.highlighted == nil)
        menu.move(.down)
        #expect(menu.highlighted == 1)
        menu.move(.down)
        #expect(menu.highlighted == 4)
        menu.move(.down)
        menu.move(.down)
        #expect(menu.highlighted == 1)
        menu.move(.up)
        #expect(menu.highlighted == 5)
    }

    @Test func upFromNothingStartsAtTheEnd() {
        var menu = MenuNavigator(entries: entries)
        menu.move(.up)
        #expect(menu.highlighted == 5)
    }

    @Test func homeAndEnd() {
        var menu = MenuNavigator(entries: entries, highlighted: 4)
        menu.move(.last)
        #expect(menu.highlighted == 5)
        menu.move(.first)
        #expect(menu.highlighted == 1)
    }

    @Test func ignoresAnInitialPositionThatCannotBeChosen() {
        #expect(MenuNavigator(entries: entries, highlighted: 2).highlighted == nil)
        #expect(MenuNavigator(entries: entries, highlighted: 99).highlighted == nil)
        #expect(MenuNavigator(entries: entries, highlighted: 4).highlighted == 4)
    }

    @Test func hoverFollowsThePointer() {
        var menu = MenuNavigator(entries: entries)
        menu.hover(1)
        #expect(menu.highlighted == 1)
        menu.hover(2)
        #expect(menu.highlighted == 1)
        menu.hover(nil)
        #expect(menu.highlighted == nil)
    }

    @Test func typingFindsByPrefixWithoutAccentsOrCase() {
        var menu = MenuNavigator(entries: entries)
        check(&menu, types: "a", at: 0, true)
        check(&menu, types: "G", at: 0.2, true)
        #expect(menu.highlighted == 4)
        // After a pause a new search starts.
        check(&menu, types: "a", at: 5, true)
        check(&menu, types: "v", at: 5.1, true)
        #expect(menu.highlighted == 5)
    }

    @Test func repeatingALetterCycles() {
        var menu = MenuNavigator(entries: entries)
        var visited: [Int?] = []
        for step in 0..<4 {
            _ = menu.type("a", at: Double(step) * 0.2)
            visited.append(menu.highlighted)
        }
        #expect(visited == [1, 4, 5, 1])
    }

    @Test func typingWithoutAMatchKeepsThePlace() {
        var menu = MenuNavigator(entries: entries, highlighted: 4)
        check(&menu, types: "z", at: 0, true)
        #expect(menu.highlighted == 4)
    }

    @Test func spaceAndControlCharactersAreNotASearch() {
        var menu = MenuNavigator(entries: entries, highlighted: 1)
        check(&menu, types: " ", at: 0, false)
        check(&menu, types: "", at: 0, false)
        check(&menu, types: "\u{1B}", at: 0, false)
        #expect(menu.highlighted == 1)
    }

    @Test func aMenuWithNothingToChooseIsHarmless() {
        var menu = MenuNavigator(entries: [.init(title: "Empty", isSelectable: false)])
        for move in [MenuNavigator.Move.up, .down, .first, .last] { menu.move(move) }
        #expect(menu.highlighted == nil)
        #expect(MenuNavigator(entries: []).highlighted == nil)
    }
}
