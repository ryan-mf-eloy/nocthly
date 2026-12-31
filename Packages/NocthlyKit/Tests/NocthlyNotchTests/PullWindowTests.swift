import AppKit
import NocthlyCore
import SwiftUI
import Testing
@testable import NocthlyNotch

/// The gesture through the real windows, with the events the system makes. Nothing is posted: they go straight to the view.
@MainActor
@Suite("Pulling through the windows", .serialized)
struct PullWindowTests {
    private let model = NotchModel()
    private let settings = SettingsStore(fileURL: nil)
    private let factory = StealthWindowFactory(hidesFromCapture: true)
    private let controller: NotchController

    init() throws {
        _ = NSApplication.shared
        try #require(!NSScreen.screens.isEmpty, "needs a display")
        controller = NotchController(
            model: model, settings: settings, factory: factory,
            slots: NotchSlots(
                background: { _ in Color.black }, expanded: { _ in EmptyView() }, navigation: { _ in EmptyView() },
                compactLeading: { _ in EmptyView() }, compactTrailing: { _ in EmptyView() }, peek: { _ in EmptyView() }
            )
        )
    }

    private func startOverHousing() throws -> (area: PullArea, panel: StealthPanel) {
        controller.simulatedHousing = CGSize(width: 190, height: 34)
        controller.start()
        let panel = try #require(factory.live.first { $0.panel is PullPanel }?.panel)
        return (try #require(panel.contentView as? PullArea), panel)
    }

    /// Two fingers that went this far, down when positive, as a trackpad tells it.
    private func fingers(_ phase: CGScrollPhase, _ down: Int32 = 0, sideways: Int32 = 0) throws -> NSEvent {
        func event(_ sign: Int32) throws -> NSEvent {
            let event = try #require(CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: sign * down, wheel2: sign * sideways, wheel3: 0
            ))
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
            return try #require(NSEvent(cgEvent: event))
        }
        // Events of the system come turned around for those who scroll naturally.
        let natural = try event(1)
        return natural.isDirectionInvertedFromDevice ? natural : try event(-1)
    }

    private func pull(_ area: PullArea, by steps: [Int32], leaving: CGScrollPhase? = .ended) throws {
        for (index, step) in steps.enumerated() { area.onScroll?(try fingers(index == 0 ? .began : .changed, step)) }
        if let leaving { area.onScroll?(try fingers(leaving)) }
    }

    @Test func theAreaIsHiddenAndTakesNothingButThePointer() throws {
        let (_, panel) = try startOverHousing()
        defer { controller.stop() }
        #expect(panel.sharingType == .none)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.canBecomeKey && !panel.canBecomeMain)
        #expect(!panel.ignoresMouseEvents)
        #expect(!panel.acceptsMouseMovedEvents, "each movement of the pointer would wake the app")
        #expect(panel.level.rawValue > NotchPanel(frame: .zero, hiddenFromCapture: true).level.rawValue)
        #expect(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]))
    }

    @Test func theAreaIsOnlyThereWhileTheNotchIsClosed() throws {
        let (_, panel) = try startOverHousing()
        defer { controller.stop() }
        let screen = try #require(controller.screen)
        #expect(panel.isVisible)
        #expect(panel.frame.maxY == screen.frame.maxY && panel.frame.height == 34)
        #expect(panel.frame.width <= 190 && panel.frame.width > 187)
        #expect(controller.pullWatch == ["area"])

        model.send(.open(.home))
        #expect(!panel.isVisible)
        #expect(controller.pullWatch.isEmpty)
        model.send(.close)
        #expect(panel.isVisible)
        // The stop button is in the panel, which takes the pointer itself.
        model.send(.activities([.recording(startedAt: .now)]))
        #expect(!panel.isVisible)
        model.send(.activities([.meeting(id: UUID(), startedAt: .now)]))
        #expect(panel.isVisible)
        #expect(panel.frame.width <= 190, "never over the menus beside it")
        controller.panic()
        #expect(panel.isVisible)

        controller.stop()
        #expect(factory.live.isEmpty)
        #expect(controller.pullWatch.isEmpty)
    }

    @Test func aScreenWithoutAHousingIsOnlyWatched() throws {
        controller.start()
        defer { controller.stop() }
        #expect(controller.pullWatch == [model.hasPhysicalNotch ? "area" : "scrolling"])
        #expect(factory.live.count == (model.hasPhysicalNotch ? 2 : 1))
        model.send(.open(.home))
        #expect(controller.pullWatch.isEmpty)
    }

    @Test func theSettingTurnsItOff() throws {
        settings.settings.general.opensWithPull = false
        controller.simulatedHousing = CGSize(width: 190, height: 34)
        controller.start()
        defer { controller.stop() }
        #expect(controller.pullWatch.isEmpty)
        #expect(factory.live.count == 1)
    }

    @Test func twoFingersDownOpenThePanelAndLeaveTheKeyboard() throws {
        let (area, _) = try startOverHousing()
        defer { controller.stop() }
        try pull(area, by: [20, 20, 20, 20], leaving: nil)
        #expect(model.state.phase == .disguised, "not before the fingers leave")
        area.onScroll?(try fingers(.ended))
        #expect(model.state.phase == .expanded(.home))
        #expect(!model.hasKeyboard)
        #expect(factory.live.allSatisfy { !$0.panel.canBecomeKey })
    }

    @Test func leavingEarlyOrGoingSidewaysKeepsItClosed() throws {
        let (area, _) = try startOverHousing()
        defer { controller.stop() }
        try pull(area, by: [9, 6])
        #expect(model.state.phase == .disguised)
        try pull(area, by: [30, 30, 30], leaving: .cancelled)
        #expect(model.state.phase == .disguised)
        area.onScroll?(try fingers(.began, 2, sideways: 40))
        area.onScroll?(try fingers(.changed, 90))
        area.onScroll?(try fingers(.ended))
        #expect(model.state.phase == .disguised)
    }

    /// A shortcut, for example. The same fingers do not close it or scroll it when they leave.
    @Test func thePanelMayOpenInTheMiddleOfAPull() throws {
        let (area, _) = try startOverHousing()
        defer { controller.stop() }
        try pull(area, by: [20, 20], leaving: nil)
        model.send(.open(.settings(.general)))
        area.onScroll?(try fingers(.changed, 60))
        area.onScroll?(try fingers(.ended))
        #expect(model.state.phase == .expanded(.settings(.general)))
    }

    @Test func itOpensWhereAClickWould() throws {
        let (area, _) = try startOverHousing()
        defer { controller.stop() }
        model.send(.open(.notes(note: nil)))
        model.send(.close)
        try pull(area, by: [30, 30, 30])
        #expect(model.state.phase == .expanded(.notes(note: nil)))
        model.send(.close)
        area.onClick?()
        #expect(model.state.phase == .expanded(.notes(note: nil)))
    }
}

@MainActor
@Suite("Presentation of the pull")
struct PullPresentationTests {
    private func closed() -> NotchPresentation {
        NotchPresentation(notchSize: CGSize(width: 185, height: 32), hasPhysicalNotch: true)
    }

    @Test func theNotchGoesWithTheFingersAndBack() {
        let presentation = closed(), rest = presentation.metrics
        presentation.pull(by: 48, isEnough: true)
        #expect(presentation.metrics.height == rest.height + 48)
        #expect(presentation.pull == .init(drop: 48, place: 32, isEnough: true))
        // From its place each time, not from where it was.
        presentation.pull(by: 20, isEnough: false)
        #expect(presentation.metrics.height == rest.height + 20)
        #expect(presentation.letGo() > 0)
        #expect(presentation.metrics == rest)
        #expect(presentation.pull == nil)
    }

    @Test func openingEndsThePull() {
        let presentation = closed()
        presentation.pull(by: 60, isEnough: true)
        _ = presentation.show(.expanded(.home))
        #expect(presentation.pull == nil)
        #expect(presentation.metrics.height == NotchLayout.size(for: .home).height)
        presentation.cut(to: .disguised)
        presentation.pull(by: 60, isEnough: true)
        presentation.cut(to: .disguised)
        #expect(presentation.pull == nil)
        #expect(presentation.metrics.height == 32)
    }

    @Test func theHintComesAndGoes() {
        let presentation = closed(), rest = presentation.metrics
        presentation.swell(true)
        #expect(presentation.metrics == rest.swollen)
        presentation.swell(false)
        #expect(presentation.metrics == rest)
        // The fingers take it from its place, whatever the hint was doing.
        presentation.swell(true)
        presentation.pull(by: 10, isEnough: false)
        presentation.swell(false)
        #expect(presentation.metrics.height == rest.height + 10)
    }
}
