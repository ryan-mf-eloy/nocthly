import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import NocthlyCore

@Suite("Notch geometry")
struct NotchGeometryTests {
    let macBookPro14 = ScreenMetrics(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        topSafeInset: 32, auxiliaryLeftWidth: 663.5, auxiliaryRightWidth: 663.5, menuBarHeight: 33
    )

    @Test func physicalNotchUsesAuxiliaryAreas() {
        let notch = NotchGeometry.resolve(macBookPro14)
        #expect(notch.isPhysical)
        #expect(notch.size == CGSize(width: 185, height: 32))
        #expect(notch.centerX == 756)
        #expect(notch.topY == 982)
    }

    @Test func screensWithoutNotchGetAPill() {
        let notch = NotchGeometry.resolve(ScreenMetrics(
            frame: CGRect(x: 1512, y: 100, width: 1920, height: 1080),
            topSafeInset: 0, auxiliaryLeftWidth: nil, auxiliaryRightWidth: nil, menuBarHeight: 24
        ))
        #expect(!notch.isPhysical)
        #expect(notch.size.width == NotchGeometry.virtualWidth)
        #expect(notch.centerX == 2472)
        #expect(notch.topY == 1180)
    }

    @Test func canvasHangsFromTheTopEdge() {
        let frame = NotchGeometry.resolve(macBookPro14).canvasFrame(size: CGSize(width: 800, height: 600))
        #expect(frame == CGRect(x: 356, y: 382, width: 800, height: 600))
    }
}
