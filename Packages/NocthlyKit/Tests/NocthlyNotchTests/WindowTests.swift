import AppKit
import NocthlyCore
import NocthlyDesign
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
        #expect(PullPanel(frame: frame, hiddenFromCapture: true).sharingType == .none)
        #expect(PullPanel(frame: frame, hiddenFromCapture: false).sharingType == .readOnly)
        #expect(OverlayPanel(frame: frame, hiddenFromCapture: true).sharingType == .none)
        #expect(EditorPanel(frame: frame, hiddenFromCapture: true).sharingType == .none)
    }

    /// After the window comes the app, which would answer with a menu of the system.
    @Test func theKeyForContextMenusStopsAtTheWindow() throws {
        final class Next: NSResponder {
            var hasAnswered = false
            override func contextMenuKeyDown(_ event: NSEvent) { hasAnswered = true }
        }
        let panel = NotchPanel(frame: frame, hiddenFromCapture: true), next = Next()
        panel.nextResponder = next
        panel.contextMenuKeyDown(try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0, windowNumber: 0, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        )))
        #expect(!next.hasAnswered)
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

    @Test func theGuideNeverTakesTheKeyboardAndHidesWithTheRest() {
        let window = StealthWindowFactory(hidesFromCapture: true).makeGuide(frame: frame)
        #expect(window.panel.sharingType == .none)
        #expect(window.panel.styleMask.contains(.nonactivatingPanel))
        #expect(!window.panel.canBecomeKey && !window.panel.canBecomeMain)
        #expect(window.panel.level == .floating)
        #expect(!window.panel.hidesOnDeactivate)
        window.close()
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

    @Test func rebuildingThePanelIsNotLosingTheKeyboard() {
        let factory = StealthWindowFactory(hidesFromCapture: true)
        let window = factory.makeNotchWindow(frame: frame)
        window.panel.acceptsKey = true
        window.show(takingKeyboard: true)
        defer { window.close() }
        var losses = 0
        window.onKeyboardLost = { losses += 1 }
        factory.setHidesFromCapture(false)
        #expect(losses == 0)
    }

    @Test func onlyAPlaceToWriteAsksForTheKeyboard() {
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
        let label = NSTextField(labelWithString: "t")
        label.frame = CGRect(x: 0, y: 40, width: 100, height: 20)
        view.addSubview(field)
        view.addSubview(label)
        let panel = NotchPanel(frame: frame, hiddenFromCapture: true)
        panel.contentView = view
        #expect(view.wantsKeyboard(at: CGPoint(x: 50, y: 10)))
        #expect(!view.wantsKeyboard(at: CGPoint(x: 50, y: 50)))
        #expect(!view.wantsKeyboard(at: CGPoint(x: 200, y: 10)))
        field.isHidden = true
        #expect(!view.wantsKeyboard(at: CGPoint(x: 50, y: 10)))
    }

    /// The marks of SwiftUI views become views of AppKit in the same order.
    @Test func theFieldsOfTheDesignSystemAskForTheKeyboard() {
        let window = StealthWindowFactory(hidesFromCapture: true).makeNotchWindow(frame: frame)
        window.setContent(VStack(spacing: 0) {
            NTextField("x", text: .constant("")).frame(height: 100)
            Color.clear.frame(height: 100)
        })
        window.show()
        defer { window.close() }
        let content = window.panel.contentView
        #expect(content?.wantsKeyboard(at: CGPoint(x: 150, y: 150)) == true)
        #expect(content?.wantsKeyboard(at: CGPoint(x: 150, y: 50)) == false)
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
        #expect(factory.live.count == (model.hasPhysicalNotch ? 2 : 1), "over a camera housing there is one more, to pull it")
        #expect(panel.sharingType == .none)
        #expect(panel.isVisible == model.hasPhysicalNotch)
        #expect(!panel.canBecomeKey)
        #expect(controller.screen != nil)

        model.send(.toggle)
        #expect(panel.isVisible)
        #expect(!panel.canBecomeKey, "the app in front keeps the keyboard")
        model.send(.borrowKeyboard)
        #expect(panel.canBecomeKey)
        model.returnKeyboard()
        #expect(!panel.canBecomeKey)
        #expect(!panel.isKeyWindow)
        #expect(panel.isVisible, "giving the keyboard back must not make the panel blink")
        model.write(in: .home)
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
        #expect(presentation.metrics.height == NotchLayout.size(for: .home).height)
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

    @Test func anotherDisplayKeepsTheHeightTheScreenAskedFor() {
        let presentation = NotchPresentation()
        _ = presentation.show(.expanded(.connections))
        _ = presentation.fit(220)
        presentation.cut(to: .expanded(.connections), panelHeight: 220)
        #expect(presentation.panelHeight == 220)
        #expect(presentation.metrics.height == 220)
        presentation.cut(to: .disguised)
        #expect(presentation.panelHeight == nil)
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
