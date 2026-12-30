import CoreGraphics
import Foundation
import Testing
@testable import NocthlyCapture

struct RedactionTests {
    /// Black strokes on white, as thin and dense as text.
    private func stripes(width: Int, height: Int, phase: Int = 0) -> PixelBuffer {
        var buffer = PixelBuffer(width: width, height: height)
        for y in 0..<height {
            for x in 0..<width {
                let value: UInt8 = (x + phase) / 3 % 2 == 0 ? 0 : 255
                let index = (y * width + x) * 4
                buffer.bytes.replaceSubrange(index..<index + 4, with: [value, value, value, 255])
            }
        }
        return buffer
    }

    @Test func cellsAreCoarse() {
        #expect(Redaction.cellSize(width: 300, height: 40) == Redaction.minimumCell)
        #expect(Redaction.cellSize(width: 1600, height: 800) == 100)
    }

    @Test func mosaicHasOnePixelPerCell() {
        let mosaic = Redaction.mosaic(of: stripes(width: 300, height: 60), cell: 28, seed: 1)
        #expect(mosaic.width == 10 && mosaic.height == 2)
        let tiny = Redaction.mosaic(of: stripes(width: 5, height: 5), cell: 28, seed: 1)
        #expect(tiny.width == 1 && tiny.height == 1)
    }

    @Test func differentTextGivesTheSameColours() {
        // Each cell holds the same amount of ink in both; only its position differs.
        let first = Redaction.mosaic(of: stripes(width: 300, height: 60), cell: 30, seed: 7)
        let second = Redaction.mosaic(of: stripes(width: 300, height: 60, phase: 1), cell: 30, seed: 7)
        #expect(first == second)
    }

    @Test func noiseIsStablePerAnnotationAndDiffersBetweenThem() {
        let source = stripes(width: 280, height: 56)
        let id = UUID()
        let first = Redaction.mosaic(of: source, cell: 28, seed: Redaction.seed(for: id))
        #expect(first == Redaction.mosaic(of: source, cell: 28, seed: Redaction.seed(for: id)))
        #expect(first != Redaction.mosaic(of: source, cell: 28, seed: Redaction.seed(for: UUID())))
    }

    @Test func smoothingAddsNoDetail() {
        let mosaic = Redaction.mosaic(of: stripes(width: 280, height: 56), cell: 28, seed: 3)
        let smooth = Redaction.smoothed(mosaic, width: 70, height: 14)
        #expect(smooth.width == 70 && smooth.height == 14)
        let values = (0..<70).map { Int(smooth[$0, 7].red) }
        let steps = zip(values, values.dropFirst()).map { abs($0 - $1) }
        #expect((steps.max() ?? 0) <= 6)
        #expect(smooth[35, 7].alpha == 255)
    }

    @Test func colourNeverExceedsAlpha() {
        var buffer = PixelBuffer(width: 60, height: 60)
        for index in stride(from: 0, to: buffer.bytes.count, by: 4) { buffer.bytes.replaceSubrange(index..<index + 4, with: [40, 40, 40, 40]) }
        for seed in 0..<20 {
            let mosaic = Redaction.mosaic(of: buffer, cell: 28, seed: UInt64(seed))
            #expect(mosaic[0, 0].red <= mosaic[0, 0].alpha)
        }
    }
}
