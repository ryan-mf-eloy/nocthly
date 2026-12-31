import Foundation
import NocthlyCore

/// A fingerprint of an image that barely moves with noise, compression or a pointer, but does with new content.
///
/// Difference hash on a greyscale thumbnail: one bit for each pair of horizontal neighbours.
struct PerceptualHash: Hashable, Sendable {
    /// Thumbnail to decode. Fine enough to tell lines of text apart on a slide.
    static let width = 33
    static let height = 32
    static let bitCount = (width - 1) * height

    /// Grey levels two neighbours must differ to count as an edge, so flat areas do not flicker.
    private static let edge = 3

    private let words: [UInt64]

    /// - Parameter pixels: `width * height` grey values, row by row.
    init?(pixels: [UInt8]) {
        guard pixels.count == Self.width * Self.height else { return nil }
        words = Self.words(pixels)
    }

    private static func words(_ pixels: [UInt8]) -> [UInt64] {
        var words = [UInt64](repeating: 0, count: Self.bitCount / 64)
        var bit = 0
        for row in 0..<Self.height {
            for column in 0..<(Self.width - 1) {
                let index = row * Self.width + column
                if Int(pixels[index]) > Int(pixels[index + 1]) + Self.edge { words[bit / 64] |= 1 << UInt64(bit % 64) }
                bit += 1
            }
        }
        return words
    }

    /// Of a part of a larger picture, scaled down by averaging.
    init(_ image: GreyImage, area: PixelArea) {
        var pixels: [UInt8] = []
        pixels.reserveCapacity(Self.width * Self.height)
        func range(_ index: Int, of count: Int, from start: Int, length: Int) -> Range<Int> {
            let low = start + index * length / count
            return low..<max(low + 1, start + (index + 1) * length / count)
        }
        for row in 0..<Self.height {
            let rows = range(row, of: Self.height, from: area.y, length: area.height)
            for column in 0..<Self.width {
                let columns = range(column, of: Self.width, from: area.x, length: area.width)
                var sum = 0
                for y in rows { for x in columns { sum += Int(image.pixels[y * image.width + x]) } }
                pixels.append(UInt8(sum / (rows.count * columns.count)))
            }
        }
        words = Self.words(pixels)
    }

    /// 0 for the same picture, 1 for the opposite one.
    func distance(to other: PerceptualHash) -> Double {
        let bits = zip(words, other.words).reduce(0) { $0 + ($1.0 ^ $1.1).nonzeroBitCount }
        return Double(bits) / Double(Self.bitCount)
    }
}
