import CoreGraphics
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyNotch

@Suite("Where the guide stands")
struct GuideGeometryTests {
    let card = CGSize(width: 272, height: 156)
    /// A 14-inch MacBook Pro, without the menu bar.
    let area = CGRect(x: 0, y: 0, width: 1512, height: 945)

    @Test func standsAtTheRightLevelWithTheList() {
        let window = CGRect(x: 100, y: 200, width: 780, height: 600)
        let place = GuideGeometry.place(card, beside: window, in: area)
        #expect(place.side == .right)
        #expect(place.card.minX == window.maxX + GuideGeometry.gap)
        #expect(place.card.maxY == window.maxY - GuideGeometry.listTop)
    }

    @Test func goesWhereThereIsRoomAndNeverOverTheWindow() {
        let atTheRight = CGRect(x: 700, y: 200, width: 780, height: 600)
        #expect(GuideGeometry.place(card, beside: atTheRight, in: area).side == .left)
        let wide = CGRect(x: 100, y: 300, width: 1300, height: 600)
        #expect(GuideGeometry.place(card, beside: wide, in: area).side == .below)
        for window in [atTheRight, wide] {
            let place = GuideGeometry.place(card, beside: window, in: area)
            #expect(!place.card.intersects(window))
            #expect(area.contains(place.card))
        }
    }

    @Test func withoutRoomItCoversTheSidebarAndNotTheSwitches() {
        let full = CGRect(x: 0, y: 0, width: 1512, height: 945)
        let place = GuideGeometry.place(card, beside: full, in: area)
        #expect(place.side == .over)
        #expect(place.card.minX == full.minX && place.card.minY == full.minY + GuideGeometry.gap)
        let moved = CGRect(x: 300, y: 0, width: 1212, height: 945)
        #expect(GuideGeometry.place(card, beside: moved, in: CGRect(x: 230, y: 0, width: 1282, height: 945)).card.maxX <= moved.minX + GuideGeometry.sidebar)
    }

    @Test func aWindowPartlyOffScreenKeepsTheCardOnIt() {
        for y in [-400.0, 700] {
            let place = GuideGeometry.place(card, beside: CGRect(x: 100, y: y, width: 780, height: 600), in: area)
            #expect(area.contains(place.card))
        }
    }

    @Test func theListOfWindowsCountsFromTheTop() {
        let flipped = GuideGeometry.flipped(CGRect(x: 10, y: 40, width: 300, height: 200), mainHeight: 982)
        #expect(flipped == CGRect(x: 10, y: 742, width: 300, height: 200))
        // A display above the main one.
        #expect(GuideGeometry.flipped(CGRect(x: 0, y: -500, width: 100, height: 100), mainHeight: 982).minY == 1382)
    }

    @Test func findsTheMainWindow() {
        func window(_ id: UInt32, owner: Int32 = 7, layer: Int = 0, alpha: Double = 1, _ width: CGFloat, _ height: CGFloat) -> ScreenWindow {
            ScreenWindow(id: id, owner: owner, layer: layer, alpha: alpha, frame: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let windows = [
            window(1, 200, 100), window(2, 700, 500), window(3, 780, 600), window(4, owner: 8, 1400, 900), window(5, layer: 101, 900, 800),
            window(6, alpha: 0, 1000, 800),
        ]
        #expect(GuideGeometry.mainWindow(of: 7, in: windows)?.id == 3)
        #expect(GuideGeometry.mainWindow(of: 9, in: windows) == nil)
    }

    @Test func usesTheDisplayTheWindowIsOn() {
        let other = CGRect(x: 1512, y: 0, width: 1920, height: 1055)
        #expect(GuideGeometry.screen(of: CGRect(x: 1400, y: 100, width: 780, height: 600), among: [area, other]) == other)
        #expect(GuideGeometry.screen(of: CGRect(x: 100, y: 100, width: 780, height: 600), among: [area, other]) == area)
    }
}

@Suite("Following System Settings")
struct GuideTrackerTests {
    let window = CGRect(x: 100, y: 100, width: 780, height: 600)

    @Test func standsBesideAndFollows() {
        var tracker = GuideTracker()
        #expect(tracker.look(at: nil, isPrivate: false, now: 0) == .hide)
        #expect(tracker.look(at: window, isPrivate: false, now: 1) == .stand(beside: window))
        #expect(tracker.pause(isDragging: false, now: 1) == GuideTracker.calm)
        let moved = window.offsetBy(dx: 5, dy: 0)
        #expect(tracker.look(at: moved, isPrivate: false, now: 2) == .stand(beside: moved))
        #expect(tracker.pause(isDragging: false, now: 2.1) == GuideTracker.moving)
        #expect(tracker.pause(isDragging: false, now: 3) == GuideTracker.calm)
        #expect(tracker.pause(isDragging: true, now: 3) == GuideTracker.moving)
    }

    @Test func aBlinkOfTheWindowIsNotTheEnd() {
        var tracker = GuideTracker()
        _ = tracker.look(at: window, isPrivate: false, now: 0)
        #expect(tracker.look(at: nil, isPrivate: false, now: 1) == .stay)
        #expect(tracker.look(at: nil, isPrivate: false, now: 1.2) == .stay)
        #expect(tracker.look(at: window, isPrivate: false, now: 1.3) == .stand(beside: window))
        _ = tracker.look(at: nil, isPrivate: false, now: 2)
        #expect(tracker.look(at: nil, isPrivate: false, now: 2.5) == .hide)
        #expect(!tracker.isShowing)
    }

    @Test func nothingStandsBesideAPassword() {
        var tracker = GuideTracker()
        _ = tracker.look(at: window, isPrivate: false, now: 0)
        #expect(tracker.look(at: window, isPrivate: true, now: 0.25) == .hide)
        #expect(tracker.pause(isDragging: true, now: 0.25) == GuideTracker.calm)
        #expect(tracker.look(at: window, isPrivate: false, now: 5) == .stand(beside: window))
    }

    @Test func helpComesOnlyAfterTimeInFrontOfTheCard() {
        var tracker = GuideTracker()
        for second in 0...9 { _ = tracker.look(at: window, isPrivate: false, now: Double(second)) }
        #expect(GuideHint.after(tracker.shown) == .none)
        for second in 10...60 { _ = tracker.look(at: nil, isPrivate: false, now: Double(second)) }
        #expect(GuideHint.after(tracker.shown) == .none)
        for second in 61...75 { _ = tracker.look(at: window, isPrivate: false, now: Double(second)) }
        #expect(GuideHint.after(tracker.shown) == .add)
        for second in 76...100 { _ = tracker.look(at: window, isPrivate: false, now: Double(second)) }
        #expect(GuideHint.after(tracker.shown) == .renew)
    }
}

@Suite("Coming back after macOS closed the app")
struct GuideReturnTests {
    @Test(arguments: [NotchRoute.onboarding, .home, .settings(.privacy), .captures(capture: nil), .meetings(meeting: nil)])
    func remembersTheScreen(route: NotchRoute) {
        let date = Date(timeIntervalSince1970: 1_000)
        #expect(GuideReturn(GuideReturn(route, at: date).stored) == GuideReturn(route, at: date))
    }

    @Test func onlyForAWhileAndOnlyOnce() throws {
        let name = "guide-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let now = Date(timeIntervalSince1970: 50_000)
        GuideReturn.save(GuideReturn(.settings(.privacy), at: now), in: defaults)
        #expect(GuideReturn.take(at: now + 60, from: defaults) == .settings(.privacy))
        #expect(GuideReturn.take(at: now + 60, from: defaults) == nil)
        GuideReturn.save(GuideReturn(.home, at: now), in: defaults)
        #expect(GuideReturn.take(at: now + GuideReturn.lasts + 1, from: defaults) == nil)
    }

    @Test func whatItDoesNotKnowIsIgnored() {
        #expect(GuideReturn(["date": Date.now, "screen": "somewhere"]) == nil)
        #expect(GuideReturn(["screen": "home"]) == nil)
        #expect(GuideReturn(["date": Date.now, "screen": "settings", "section": "gone"]) == nil)
    }
}
