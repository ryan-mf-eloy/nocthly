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

    /// "4d7" in the seven segments of a calculator, black on white, almost as tall as the area.
    private func number(_ digit: Int, height: Int) -> PixelBuffer {
        let segments = ["abcdef", "bc", "abged", "abgcd", "fgbc", "afgcd", "afgedc", "abc", "abcdefg", "abcdfg"]
        let (margin, wide, stroke, step) = (height / 8, height / 2, height / 8, height * 2 / 3)
        var buffer = PixelBuffer(width: step * 3 + margin, height: height + margin * 2)
        for index in buffer.bytes.indices { buffer.bytes[index] = 255 }
        func fill(_ x: Int, _ y: Int, _ width: Int, _ height: Int) {
            for row in y..<y + height {
                for column in x..<x + width {
                    let index = (row * buffer.width + column) * 4
                    buffer.bytes.replaceSubrange(index..<index + 3, with: [0, 0, 0])
                }
            }
        }
        for (position, value) in [4, digit, 7].enumerated() {
            let left = margin + position * step
            for segment in segments[value] {
                switch segment {
                case "a": fill(left, margin, wide, stroke)
                case "b": fill(left + wide - stroke, margin, stroke, height / 2)
                case "c": fill(left + wide - stroke, margin + height / 2, stroke, height / 2)
                case "d": fill(left, margin + height - stroke, wide, stroke)
                case "e": fill(left, margin + height / 2, stroke, height / 2)
                case "f": fill(left, margin, stroke, height / 2)
                default: fill(left, margin + height / 2 - stroke / 2, wide, stroke)
                }
            }
        }
        return buffer
    }

    /// The person who gets the picture knows the font and tries every digit.
    @Test(arguments: [24, 48, 96, 200, 400])
    func noSizeOfTextCanBeReadBack(height: Int) {
        func distance(_ first: PixelBuffer, _ second: PixelBuffer) -> Int {
            zip(first.bytes, second.bytes).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        }
        let guesses = (0...9).map { Redaction.mosaic(of: number($0, height: height), seed: 999) }
        var right = 0
        for digit in 0...9 {
            for seed in 1...4 {
                let seen = Redaction.mosaic(of: number(digit, height: height), seed: UInt64(seed))
                let best = guesses.indices.min { distance(guesses[$0], seen) < distance(guesses[$1], seen) }
                if best == digit { right += 1 }
            }
        }
        #expect(right <= 12, "four of forty is what chance gives")
    }

    @Test func cellsAreAsLargeAsTheAreaIsNarrow() {
        #expect(Redaction.cellSize(width: 300, height: 20) == Redaction.minimumCell)
        #expect(Redaction.cellSize(width: 300, height: 200) == 200)
        #expect(Redaction.cellSize(width: 120, height: 900) == 120)
    }

    @Test func mosaicHasOnePixelPerTile() {
        let mosaic = Redaction.mosaic(of: stripes(width: 300, height: 56), seed: 1)
        #expect(mosaic.width == 21 && mosaic.height == 4)
        let tiny = Redaction.mosaic(of: stripes(width: 5, height: 5), seed: 1)
        #expect(tiny.width == 1 && tiny.height == 1)
        // A reduced reading of a large area looks the same as the whole one.
        let large = Redaction.mosaic(of: stripes(width: 300, height: 56), size: PixelSize(width: 3000, height: 560), seed: 1)
        #expect(large.width == 42 && large.height == 8)
    }

    @Test func differentTextGivesTheSameColours() {
        // Each cell holds the same amount of ink in both; only its position differs.
        let first = Redaction.mosaic(of: stripes(width: 300, height: 60), seed: 7)
        let second = Redaction.mosaic(of: stripes(width: 300, height: 60, phase: 1), seed: 7)
        #expect(first == second)
    }

    @Test func noiseIsStablePerAnnotationAndDiffersBetweenThem() {
        let source = stripes(width: 280, height: 56)
        let id = UUID()
        let first = Redaction.mosaic(of: source, seed: Redaction.seed(for: id))
        #expect(first == Redaction.mosaic(of: source, seed: Redaction.seed(for: id)))
        #expect(first != Redaction.mosaic(of: source, seed: Redaction.seed(for: UUID())))
    }

    @Test func smoothingAddsNoDetail() {
        var mosaic = PixelBuffer(width: 10, height: 2)
        for index in mosaic.bytes.indices { mosaic.bytes[index] = index % 4 == 3 ? 255 : index / 4 % 2 == 0 ? 120 : 150 }
        let smooth = Redaction.smoothed(mosaic, width: 70, height: 14)
        #expect(smooth.width == 70 && smooth.height == 14)
        let values = (0..<70).map { Int(smooth[$0, 7].red) }
        let steps = zip(values, values.dropFirst()).map { abs($0 - $1) }
        #expect((steps.max() ?? 0) <= 6)
        #expect(values.allSatisfy { (120...150).contains($0) })
        #expect(smooth[35, 7].alpha == 255)
    }

    @Test func colourNeverExceedsAlpha() {
        var buffer = PixelBuffer(width: 60, height: 60)
        for index in stride(from: 0, to: buffer.bytes.count, by: 4) { buffer.bytes.replaceSubrange(index..<index + 4, with: [40, 40, 40, 40]) }
        for seed in 0..<20 {
            let mosaic = Redaction.mosaic(of: buffer, seed: UInt64(seed))
            #expect(mosaic[0, 0].red <= mosaic[0, 0].alpha)
        }
    }
}
