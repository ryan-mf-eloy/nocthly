import CoreGraphics
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyCapture

struct PixelSizeTests {
    @Test func evenSizesNeverGrow() {
        #expect(PixelSize(width: 801, height: 600).even == PixelSize(width: 800, height: 600))
        #expect(PixelSize(width: 1, height: 1).even == PixelSize(width: 2, height: 2))
    }

    @Test func fittingFollowsTheOrientation() {
        #expect(PixelSize(width: 3840, height: 2160).fitted(longSide: 1280, shortSide: 720) == PixelSize(width: 1280, height: 720))
        #expect(PixelSize(width: 2160, height: 3840).fitted(longSide: 1280, shortSide: 720) == PixelSize(width: 720, height: 1280))
        #expect(PixelSize(width: 640, height: 480).fitted(longSide: 1280, shortSide: 720) == PixelSize(width: 640, height: 480))
    }

    @Test func alignmentFollowsThePixelGrid() throws {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let area = try #require(CGRect(x: 10.3, y: 10.2, width: 20.1, height: 20.4).pixelAligned(scale: 2, within: bounds))
        #expect(area == CGRect(x: 10.5, y: 10, width: 20, height: 20.5))
        let clipped = try #require(CGRect(x: 90, y: -10, width: 50, height: 30).pixelAligned(scale: 1, within: bounds))
        #expect(clipped == CGRect(x: 90, y: 0, width: 10, height: 20))
        #expect(CGRect(x: 200, y: 200, width: 10, height: 10).pixelAligned(scale: 2, within: bounds) == nil)
    }

    @Test func evenAlignmentTrimsOnePixel() throws {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let area = try #require(CGRect(x: 0, y: 0, width: 33, height: 20.5).pixelAligned(scale: 2, within: bounds, even: true))
        #expect(PixelSize(points: area.size, scale: 2) == PixelSize(width: 66, height: 40))
        #expect(CGRect(x: 0, y: 0, width: 1, height: 1).pixelAligned(scale: 1, within: bounds, even: true) == nil)
    }
}

struct RectHandleTests {
    private let rect = CGRect(x: 10, y: 20, width: 100, height: 50)

    @Test func cornerKeepsTheOppositeCorner() {
        #expect(rect.resized(dragging: .topLeft, to: CGPoint(x: 30, y: 30)) == CGRect(x: 30, y: 30, width: 80, height: 40))
        #expect(rect.resized(dragging: .bottomRight, to: CGPoint(x: 60, y: 120)) == CGRect(x: 10, y: 20, width: 50, height: 100))
    }

    @Test func sideChangesOneDimension() {
        #expect(rect.resized(dragging: .right, to: CGPoint(x: 60, y: 999)) == CGRect(x: 10, y: 20, width: 50, height: 50))
        #expect(rect.resized(dragging: .top, to: CGPoint(x: 999, y: 0)) == CGRect(x: 10, y: 0, width: 100, height: 70))
    }

    @Test func draggingPastTheOtherSideFlips() {
        #expect(rect.resized(dragging: .left, to: CGPoint(x: 150, y: 0)) == CGRect(x: 110, y: 20, width: 40, height: 50))
        #expect(rect.resized(dragging: .bottomRight, to: CGPoint(x: 0, y: 0)) == CGRect(x: 0, y: 0, width: 10, height: 20))
    }

    @Test func proportionsSurviveInsideTheBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        for handle in RectHandle.allCases {
            let result = rect.resized(dragging: handle, to: CGPoint(x: 400, y: 400), aspectRatio: 2, within: bounds)
            #expect(abs(result.width / result.height - 2) < 0.001, "\(handle)")
            #expect(bounds.insetBy(dx: -0.001, dy: -0.001).contains(result), "\(handle)")
        }
    }

    @Test func minimumIsRespected() {
        #expect(rect.resized(dragging: .bottomRight, to: CGPoint(x: 11, y: 21), minimum: 5).size == CGSize(width: 5, height: 5))
    }

    @Test func cornersWinOverSides() {
        let small = CGRect(x: 0, y: 0, width: 10, height: 10)
        #expect(RectHandle.at(CGPoint(x: 6, y: 1), of: small, tolerance: 8)?.isCorner == true)
        #expect(RectHandle.at(CGPoint(x: 60, y: 21), of: rect, tolerance: 8) == .top)
        #expect(RectHandle.at(CGPoint(x: 60, y: 45), of: rect, tolerance: 8) == nil)
    }
}

struct RecordingPlanTests {
    private let screen = CGSize(width: 1512, height: 982)

    private func plan(
        region: CGRect? = nil, scale: CGFloat = 2, quality: AppSettings.Capture.Quality = .high, fps: Int = 60, hevc: Bool = true
    ) throws -> RecordingPlan {
        try RecordingPlan(contentSize: screen, region: region, scale: scale, quality: quality, framesPerSecond: fps, supportsHEVC: hevc)
    }

    @Test func highQualityKeepsNativePixels() throws {
        let plan = try plan()
        #expect(plan.size == PixelSize(width: 3024, height: 1964))
        #expect(plan.sourceRect == nil)
        #expect(plan.codec == .hevc)
    }

    @Test func smallerQualitiesShrink() throws {
        #expect(try plan(quality: .balanced).size == PixelSize(width: 2216, height: 1440).even)
        let small = try plan(quality: .small).size
        #expect(small.width <= 1280 && small.height <= 720)
        #expect(small.width.isMultiple(of: 2) && small.height.isMultiple(of: 2))
    }

    @Test func h264StaysInsideItsLimits() throws {
        let plan = try RecordingPlan(
            contentSize: CGSize(width: 3008, height: 1692), region: nil, scale: 2, quality: .high, framesPerSecond: 60, supportsHEVC: false
        )
        #expect(plan.codec == .h264)
        #expect(plan.size.width <= 4096 && plan.size.height <= 2304)
    }

    @Test func oddRegionsLoseAPixelInsteadOfBeingScaled() throws {
        let plan = try plan(region: CGRect(x: 10, y: 10, width: 101, height: 77), scale: 1)
        #expect(plan.size == PixelSize(width: 100, height: 76))
        #expect(plan.sourceRect == CGRect(x: 10, y: 10, width: 100, height: 76))
    }

    @Test func frameRateIsClamped() throws {
        #expect(try plan(fps: 0).framesPerSecond == 1)
        #expect(try plan(fps: 500).framesPerSecond == 120)
    }

    @Test func emptyRegionFails() {
        #expect(throws: CaptureError.emptyRegion) { try plan(region: CGRect(x: 5000, y: 0, width: 10, height: 10)) }
        #expect(throws: CaptureError.emptyRegion) { try plan(region: CGRect(x: 5, y: 5, width: 0, height: 0)) }
    }
}

struct WindowListTests {
    private func window(_ id: UInt32, title: String = "Doc", size: CGSize = CGSize(width: 400, height: 300)) -> CapturableWindow {
        CapturableWindow(id: id, title: title, appName: "App", bundleID: "app", frame: CGRect(origin: .zero, size: size))
    }

    @Test func keepsRealWindowsFrontToBack() {
        let windows = [
            window(1), window(2), window(3, title: " "), window(4, size: CGSize(width: 40, height: 300)), window(5), window(6),
        ]
        #expect(WindowList.arranged(windows, frontToBack: [6, 3, 2, 1]).map(\.id) == [6, 2, 1, 5])
    }
}
