#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import NocthlyCore
import Testing
@testable import NocthlyMeetings

struct ThumbnailTests {
    private let tools = MeetingScreenTools.system(watching: NoWindows(), canSee: { false })

    private struct NoWindows: WindowWatching {
        func allWindows() async -> [WindowSnapshot] { [] }
        func glance(at window: UInt32, width: Int) async throws -> GreyImage { throw FakeFailure() }
    }

    /// Dark on the left, white on the right, with a black bottom half.
    private func image() throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: 80, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 40))
        context.setFillColor(gray: 1, alpha: 1)
        // Core Graphics counts from the bottom, so this is the top right quarter.
        context.fill(CGRect(x: 40, y: 20, width: 40, height: 20))
        let data = NSMutableData()
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func scalesToGreyRowsFromTheTop() throws {
        let pixels = try #require(tools.thumbnail(image(), 4, 4)).pixels
        #expect(pixels.count == 16)
        #expect(pixels[0] < 40)
        #expect(pixels[3] > 215)
        #expect(pixels[12] < 40)
        #expect(pixels[15] < 40)
    }

    @Test func cutsCountingFromTheTop() throws {
        let part = try #require(tools.crop(image(), CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)))
        #expect(try #require(tools.thumbnail(part, 4, 4)).pixels.allSatisfy { $0 > 215 })
        #expect(tools.crop(Data("nothing".utf8), CGRect(x: 0, y: 0, width: 1, height: 1)) == nil)
    }

    @Test func rejectsWhatIsNotAnImage() {
        #expect(tools.thumbnail(Data("nothing".utf8), 4, 4) == nil)
        #expect(tools.thumbnail(Data(), 4, 4) == nil)
        #expect(tools.thumbnail(Data([1]), 0, 4) == nil)
    }
}
#endif
