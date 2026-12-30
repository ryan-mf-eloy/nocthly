import AppKit
import KeyboardShortcuts
import NocthlyCore
import SwiftUI
import Testing
@testable import NocthlyNotch

@MainActor
@Suite("Windows", .serialized)
struct WindowTests {
    let frame = CGRect(x: 100, y: 100, width: 300, height: 200)

    /// Windows need the connection to the window server that this opens.
    init() { _ = NSApplication.shared }

    @Test func everyWindowIsBornWithItsSharingType() {
        #expect(NotchPanel(frame: frame, hiddenFromCapture: true).sharingType == .none)
        #expect(NotchPanel(frame: frame, hiddenFromCapture: false).sharingType == .readOnly)
        #expect(OverlayPanel(frame: frame, hiddenFromCapture: true).sharingType == .none)
        #expect(EditorPanel(frame: frame, hiddenFromCapture: true).sharingType == .none)
    }

    @Test func probePairIgnoresTheSetting() {
        let pair = StealthWindowFactory(hidesFromCapture: false).makeProbePair(control: frame, sentinel: frame)
        #expect(pair.control.sharingType == .readOnly)
        #expect(pair.sentinel.sharingType == .none)
        #expect(pair.sentinel.level.rawValue > pair.control.level.rawValue)
    }

    @Test func notchPanelFloatsOverEverythingAndStartsTransparentToClicks() {
        let panel = NotchPanel(frame: frame, hiddenFromCapture: true)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.level.rawValue > NSWindow.Level.mainMenu.rawValue)
        #expect(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]))
        #expect(panel.ignoresMouseEvents)
        #expect(!panel.canBecomeKey)
        panel.acceptsKey = true
        #expect(panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
    }

    @Test func changingTheSettingRebuildsLiveWindowsAndKeepsTheirContent() {
        let factory = StealthWindowFactory(hidesFromCapture: true)
        let window = factory.makeNotchWindow(frame: frame)
        window.setContent(Color.clear)
        window.panel.acceptsKey = true
        window.panel.ignoresMouseEvents = false
        let before = window.panel, content = before.contentView
        var replacements = 0
        window.onReplace = { replacements += 1 }

        factory.setHidesFromCapture(true)
        #expect(window.panel === before)
        factory.setHidesFromCapture(false)

        #expect(window.panel !== before)
        #expect(before.sharingType == .none)
        #expect(window.panel.sharingType == .readOnly)
        #expect(window.panel.contentView === content)
        #expect(window.panel.frame == frame)
        #expect(window.panel.acceptsKey)
        #expect(!window.panel.ignoresMouseEvents)
        #expect(replacements == 1)
        window.close()
    }

    @Test func closedWindowsLeaveTheRegistry() {
        let factory = StealthWindowFactory(hidesFromCapture: true)
        let window = factory.makeNotchWindow(frame: frame)
        var closedByPerson = false
        window.onClose = { closedByPerson = true }
        #expect(factory.live.count == 1)
        window.close()
        #expect(factory.live.isEmpty)
        #expect(!closedByPerson)
    }

    @Test func closingTheEditorTellsItsOwner() throws {
        let screen = try #require(NSScreen.screens.first, "needs a display")
        let factory = StealthWindowFactory(hidesFromCapture: true)
        let window = factory.makeEditor(
            size: CGSize(width: 100_000, height: 500), minSize: CGSize(width: 300, height: 200), on: screen, title: "t"
        )
        #expect(window.panel.frame.width <= screen.visibleFrame.width)
        var closed = 0
        window.onClose = { closed += 1 }
        window.panel.close()
        #expect(closed == 1)
        #expect(factory.live.isEmpty)
    }

    @Test func overlaysCoverEveryScreen() {
        let factory = StealthWindowFactory(hidesFromCapture: true)
        let overlays = factory.makeOverlays { _ in Color.clear }
        #expect(overlays.map(\.panel.frame) == NSScreen.screens.map(\.frame))
        #expect(overlays.allSatisfy { $0.panel.canBecomeKey && !$0.panel.ignoresMouseEvents })
        for overlay in overlays { overlay.close() }
        #expect(factory.live.isEmpty)
    }

    @Test func controllerFollowsTheModelFromStartToStop() throws {
        try #require(!NSScreen.screens.isEmpty, "needs a display")
        let model = NotchModel(), factory = StealthWindowFactory(hidesFromCapture: true)
        let controller = NotchController(
            model: model, settings: SettingsStore(fileURL: nil), factory: factory,
            slots: NotchSlots(
                background: { _ in Color.black }, expanded: { _ in EmptyView() }, navigation: { _ in EmptyView() },
                compactLeading: { _ in EmptyView() }, compactTrailing: { _ in EmptyView() }, peek: { _ in EmptyView() }
            )
        )
        controller.start()
        defer { controller.stop() }
        let panel = try #require(factory.live.first?.panel)
        #expect(factory.live.count == 1)
        #expect(panel.sharingType == .none)
        #expect(panel.isVisible == model.hasPhysicalNotch)
        #expect(!panel.canBecomeKey)
        #expect(controller.screen != nil)

        model.send(.toggle)
        #expect(panel.isVisible)
        #expect(panel.canBecomeKey)

        controller.panic()
        #expect(!panel.isVisible)
        #expect(!panel.canBecomeKey)
        #expect(panel.ignoresMouseEvents)

        controller.stop()
        #expect(factory.live.isEmpty)
        #expect(model.onChange == nil)
    }
}

@MainActor
@Suite("Presentation")
struct NotchPresentationTests {
    @Test func movesAndSettles() {
        let presentation = NotchPresentation(notchSize: CGSize(width: 185, height: 32), hasPhysicalNotch: true)
        #expect(presentation.isSettled)
        #expect(presentation.show(.expanded(.home)) > 0)
        #expect(!presentation.isSettled)
        #expect(presentation.metrics.height == 232)
        #expect(presentation.stage == 0)
        presentation.settle()
        #expect(presentation.isSettled)
    }

    @Test func panicReplacesTheDrawingInsteadOfAnimatingIt() {
        let presentation = NotchPresentation(
            phase: .expanded(.home), notchSize: CGSize(width: 185, height: 32), hasPhysicalNotch: true
        )
        presentation.cut(to: .disguised)
        #expect(presentation.stage == 1)
        #expect(presentation.isSettled)
        #expect(presentation.metrics.width == 185)
    }

    @Test func reducedMotionCrossfadesOnlyWhenTheShapeChanges() {
        let presentation = NotchPresentation()
        presentation.reducesMotion = true
        _ = presentation.show(.expanded(.notes(note: nil)))
        #expect(presentation.stage == 1)
        #expect(presentation.show(.expanded(.notes(note: UUID()))) == 0)
        #expect(presentation.stage == 1)
    }

    @Test func navigationSizeIsReportedOnce() {
        let presentation = NotchPresentation()
        var reports = 0
        presentation.onNavigationResize = { reports += 1 }
        presentation.navigationSize = CGSize(width: 200, height: 36)
        presentation.navigationSize = CGSize(width: 200, height: 36)
        #expect(reports == 1)
    }
}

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
