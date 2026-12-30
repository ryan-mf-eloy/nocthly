import CoreGraphics
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyCapture

struct RegionSelectionTests {
    /// A Retina main display with a standard one on its left, higher up.
    private let main = CaptureDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1500, height: 1000), scale: 2)
    private let side = CaptureDisplay(id: 2, frame: CGRect(x: -1920, y: -200, width: 1920, height: 1080), scale: 1)

    private func window(_ id: UInt32, _ frame: CGRect) -> CapturableWindow {
        CapturableWindow(id: id, title: "W\(id)", appName: "App", bundleID: "app", frame: frame)
    }

    private func selection(windows: [CapturableWindow] = [], confirmsOnRelease: Bool = true) -> RegionSelection {
        RegionSelection(displays: [main, side], windows: windows, confirmsOnRelease: confirmsOnRelease)
    }

    private func drag(_ selection: inout RegionSelection, from start: CGPoint, to end: CGPoint) {
        _ = selection.handle(.pointerMoved(start))
        _ = selection.handle(.pointerDown(start))
        _ = selection.handle(.pointerDragged(end))
    }

    // MARK: Drawing

    @Test func aDragBecomesARegionOfItsDisplay() {
        var selection = selection()
        drag(&selection, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 250))
        #expect(selection.isDragging)
        #expect(selection.pixelSize == PixelSize(width: 400, height: 300))
        #expect(selection.localRect(on: main) == CGRect(x: 100, y: 100, width: 200, height: 150))
        #expect(selection.localRect(on: side) == nil)
        let outcome = selection.handle(.pointerUp(CGPoint(x: 300, y: 250)))
        #expect(outcome == .confirmed(.region(displayID: 1, rect: CGRect(x: 100, y: 100, width: 200, height: 150))))
    }

    @Test func otherDisplaysUseTheirOwnOriginAndDensity() {
        var selection = selection()
        // Backwards, and it ends on the main display: the area stops at the edge of the first one.
        drag(&selection, from: CGPoint(x: -100, y: 200), to: CGPoint(x: 400, y: 100))
        #expect(selection.rect == CGRect(x: -100, y: 100, width: 100, height: 100))
        let outcome = selection.handle(.pointerUp(CGPoint(x: 400, y: 100)))
        #expect(outcome == .confirmed(.region(displayID: 2, rect: CGRect(x: 1820, y: 300, width: 100, height: 100))))
    }

    @Test func theResultIsOnThePixelGrid() {
        var selection = selection()
        drag(&selection, from: CGPoint(x: -500.4, y: 100.3), to: CGPoint(x: -399.7, y: 180.6))
        guard case .region(_, let rect)? = selection.target else { Issue.record("no target"); return }
        #expect(rect == CGRect(x: 1420, y: 300, width: 100, height: 81))
    }

    @Test func aClickClearsInsteadOfCapturing() {
        var selection = selection()
        drag(&selection, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 102, y: 101))
        #expect(selection.handle(.pointerUp(CGPoint(x: 102, y: 101))) == .updated)
        #expect(selection.rect == nil)
        #expect(selection.handle(.confirm) == .unchanged)
    }

    @Test func escapeCancelsInTheMiddleOfADrag() {
        var selection = selection()
        drag(&selection, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 300))
        #expect(selection.handle(.cancel) == .cancelled)
        #expect(selection.rect == nil)
        #expect(!selection.isDragging)
    }

    // MARK: Modifiers

    @Test func shiftMakesASquareAndLetsGo() {
        var selection = selection()
        drag(&selection, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 150))
        #expect(selection.handle(.modifiersChanged(.keepsAspect)) == .updated)
        #expect(selection.rect == CGRect(x: 100, y: 100, width: 200, height: 200))
        _ = selection.handle(.modifiersChanged([]))
        #expect(selection.rect == CGRect(x: 100, y: 100, width: 200, height: 50))
    }

    @Test func aSquareStaysInsideTheDisplay() {
        var selection = selection()
        _ = selection.handle(.modifiersChanged(.keepsAspect))
        drag(&selection, from: CGPoint(x: 100, y: 900), to: CGPoint(x: 900, y: 950))
        #expect(selection.rect == CGRect(x: 100, y: 900, width: 100, height: 100))
    }

    @Test func spaceMovesTheAreaDuringADrag() {
        var selection = selection()
        drag(&selection, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 200))
        #expect(selection.handle(.spaceDown) == .updated)
        #expect(selection.handle(.spaceDown) == .unchanged)
        _ = selection.handle(.pointerDragged(CGPoint(x: 250, y: 230)))
        #expect(selection.rect == CGRect(x: 150, y: 130, width: 100, height: 100))
        _ = selection.handle(.spaceUp)
        _ = selection.handle(.pointerDragged(CGPoint(x: 300, y: 300)))
        #expect(selection.rect == CGRect(x: 150, y: 130, width: 150, height: 170))
        #expect(selection.mode == .region)
    }

    @Test func spaceNeverPushesTheAreaOffTheDisplay() {
        var selection = selection()
        drag(&selection, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 200))
        _ = selection.handle(.spaceDown)
        _ = selection.handle(.pointerDragged(CGPoint(x: -900, y: 200)))
        #expect(selection.rect == CGRect(x: 0, y: 100, width: 100, height: 100))
    }

    // MARK: Snapping

    @Test func edgesStickToVisibleWindows() {
        let front = window(1, CGRect(x: 400, y: 300, width: 300, height: 200))
        let back = window(2, CGRect(x: 100, y: 100, width: 500, height: 500))
        var selection = selection(windows: [front, back])
        drag(&selection, from: CGPoint(x: 397, y: 304), to: CGPoint(x: 703, y: 495))
        #expect(selection.rect == front.frame)
        // The right edge of the back window is hidden behind the front one at this height.
        _ = selection.handle(.pointerDragged(CGPoint(x: 604, y: 400)))
        #expect(selection.rect?.maxX == 604)
        // Below the front window it can be seen.
        _ = selection.handle(.pointerDragged(CGPoint(x: 604, y: 560)))
        #expect(selection.rect?.maxX == 600)
        _ = selection.handle(.modifiersChanged(.ignoresSnapping))
        #expect(selection.rect?.maxX == 604)
    }

    @Test func edgesStickToTheDisplay() {
        var selection = selection()
        drag(&selection, from: CGPoint(x: 5, y: 3), to: CGPoint(x: 1496, y: 995))
        #expect(selection.rect == main.frame)
    }

    // MARK: Windows

    @Test func spaceSwitchesToWindowsAndAClickTakesTheFrontOne() {
        let windows = [window(1, CGRect(x: 100, y: 100, width: 200, height: 200)), window(2, CGRect(x: 0, y: 0, width: 800, height: 800))]
        var selection = selection(windows: windows)
        #expect(selection.handle(.spaceDown) == .updated)
        #expect(selection.handle(.spaceUp) == .unchanged)
        #expect(selection.mode == .window)
        _ = selection.handle(.pointerMoved(CGPoint(x: 150, y: 150)))
        #expect(selection.highlightedWindow?.id == 1)
        _ = selection.handle(.pointerMoved(CGPoint(x: 500, y: 500)))
        #expect(selection.highlightedWindow?.id == 2)
        #expect(selection.handle(.pointerDown(CGPoint(x: 500, y: 500))) == .unchanged)
        #expect(selection.handle(.pointerUp(CGPoint(x: 500, y: 500))) == .confirmed(.window(id: 2)))
        _ = selection.handle(.pointerMoved(CGPoint(x: 1400, y: 900)))
        #expect(selection.handle(.pointerUp(CGPoint(x: 1400, y: 900))) == .unchanged)
        _ = selection.handle(.spaceDown)
        #expect(selection.mode == .region)
        #expect(selection.highlightedWindow == nil)
    }

    // MARK: Adjusting before a recording

    @Test func theAreaStaysAdjustable() {
        var selection = selection(confirmsOnRelease: false)
        drag(&selection, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 200))
        #expect(selection.handle(.pointerUp(CGPoint(x: 300, y: 200))) == .updated)
        #expect(selection.hit(at: CGPoint(x: 301, y: 199)) == .handle(.bottomRight))
        #expect(selection.hit(at: CGPoint(x: 200, y: 150)) == .inside)
        #expect(selection.hit(at: CGPoint(x: 600, y: 600)) == .outside)

        drag(&selection, from: CGPoint(x: 300, y: 200), to: CGPoint(x: 400, y: 260))
        _ = selection.handle(.pointerUp(CGPoint(x: 400, y: 260)))
        #expect(selection.rect == CGRect(x: 100, y: 100, width: 300, height: 160))

        drag(&selection, from: CGPoint(x: 200, y: 150), to: CGPoint(x: 250, y: 100))
        _ = selection.handle(.pointerUp(CGPoint(x: 250, y: 100)))
        #expect(selection.rect == CGRect(x: 150, y: 50, width: 300, height: 160))

        _ = selection.handle(.nudge(dx: -1, dy: -100))
        #expect(selection.rect == CGRect(x: 149, y: 0, width: 300, height: 160))
        #expect(selection.handle(.confirm) == .confirmed(.region(displayID: 1, rect: CGRect(x: 149, y: 0, width: 300, height: 160))))

        drag(&selection, from: CGPoint(x: 900, y: 900), to: CGPoint(x: 1000, y: 950))
        #expect(selection.rect == CGRect(x: 900, y: 900, width: 100, height: 50))
    }

    @Test func resizingWithShiftKeepsTheProportions() {
        var selection = selection(confirmsOnRelease: false)
        drag(&selection, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 200))
        _ = selection.handle(.pointerUp(CGPoint(x: 300, y: 200)))
        _ = selection.handle(.modifiersChanged(.keepsAspect))
        drag(&selection, from: CGPoint(x: 300, y: 200), to: CGPoint(x: 500, y: 210))
        #expect(selection.rect == CGRect(x: 100, y: 100, width: 400, height: 200))
    }

    // MARK: Coordinates

    @Test func appKitFramesAreFlipped() {
        // A display whose bottom is 100 points above the bottom of a 1000 point high main display.
        let display = CaptureDisplay(id: 3, appKitFrame: CGRect(x: 1500, y: 100, width: 1000, height: 800), mainHeight: 1000, scale: 1)
        #expect(display.frame == CGRect(x: 1500, y: 100, width: 1000, height: 800))
        let above = CaptureDisplay(id: 4, appKitFrame: CGRect(x: 0, y: 1000, width: 1000, height: 800), mainHeight: 1000, scale: 1)
        #expect(above.frame.minY == -800)
        #expect(CaptureDisplay.flipped(CGPoint(x: 5, y: 1000), mainHeight: 1000) == CGPoint(x: 5, y: 0))
    }

    @Test func magnifierIsCenteredOnThePixel() throws {
        var selection = selection()
        _ = selection.handle(.pointerMoved(CGPoint(x: 10.6, y: 20)))
        #expect(selection.pointerDisplay?.pixel(at: selection.pointer) == CGPoint(x: 21, y: 40))
        #expect(selection.magnifierArea(radius: 5) == CGRect(x: 16, y: 35, width: 11, height: 11))
        _ = selection.handle(.pointerMoved(CGPoint(x: -1920, y: -200)))
        #expect(selection.pointerDisplay?.id == 2)
        #expect(selection.pointerDisplay?.pixel(at: selection.pointer) == .zero)
    }

    @Test func withoutDisplaysNothingHappens() {
        var selection = RegionSelection(displays: [])
        drag(&selection, from: .zero, to: CGPoint(x: 100, y: 100))
        #expect(selection.handle(.pointerUp(CGPoint(x: 100, y: 100))) != .confirmed(.display(id: 0)))
        #expect(selection.target == nil)
        #expect(!selection.isDragging)
    }
}
