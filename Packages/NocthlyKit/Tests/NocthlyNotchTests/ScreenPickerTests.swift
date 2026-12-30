import CoreGraphics
import Testing
@testable import NocthlyNotch

@Suite("Screen choice")
struct ScreenPickerTests {
    let external = ScreenCandidate(id: 1, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), hasNotch: false)
    let macBook = ScreenCandidate(id: 2, frame: CGRect(x: 1920, y: 0, width: 1512, height: 982), hasNotch: true)
    let onExternal = CGPoint(x: 900, y: 500)
    let onMacBook = CGPoint(x: 2500, y: 500)

    func pick(
        _ screens: [ScreenCandidate], current: UInt32? = nil, pointer: CGPoint, follows: Bool, opening: Bool = true
    ) -> UInt32? {
        ScreenPicker.pick(from: screens, current: current, pointer: pointer, followsPointer: follows, isOpening: opening)
    }

    @Test func prefersTheNotchedScreenWhereverThePointerIs() {
        #expect(pick([external, macBook], pointer: onExternal, follows: false) == 2)
    }

    @Test func usesTheMenuBarScreenWhenNoneHasANotch() {
        #expect(pick([external], pointer: onMacBook, follows: false) == 1)
    }

    @Test func returnsToTheNotchWhenTheLidOpens() {
        #expect(pick([external, macBook], current: 1, pointer: onExternal, follows: false, opening: false) == 2)
    }

    @Test func followsThePointerOnlyWhenOpening() {
        #expect(pick([external, macBook], current: 2, pointer: onExternal, follows: true) == 1)
        #expect(pick([external, macBook], current: 2, pointer: onExternal, follows: true, opening: false) == 2)
    }

    @Test func leavesAScreenThatWasUnplugged() {
        #expect(pick([macBook], current: 1, pointer: onMacBook, follows: true, opening: false) == 2)
        #expect(pick([macBook], current: 1, pointer: onExternal, follows: true, opening: false) == 2)
    }

    @Test func staysWhenThePointerIsNowhere() {
        #expect(pick([external, macBook], current: 2, pointer: CGPoint(x: -50, y: -50), follows: true) == 2)
    }

    @Test func noScreensNoChoice() {
        #expect(pick([], current: 1, pointer: .zero, follows: true) == nil)
        #expect(pick([], current: 1, pointer: .zero, follows: false) == nil)
    }

    @Test func pointerAtTheVeryTopIsStillOnTheScreen() {
        #expect(macBook.hasPointer(at: CGPoint(x: 2600, y: 982)))
        #expect(!macBook.hasPointer(at: CGPoint(x: 2600, y: 0)))
        #expect(!macBook.hasPointer(at: CGPoint(x: 1919.5, y: 500)))
        #expect(!external.hasPointer(at: CGPoint(x: 1920, y: 500)))
    }
}
