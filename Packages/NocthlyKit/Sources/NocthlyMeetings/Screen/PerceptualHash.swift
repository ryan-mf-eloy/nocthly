import Foundation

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
        var words = [UInt64](repeating: 0, count: Self.bitCount / 64)
        var bit = 0
        for row in 0..<Self.height {
            for column in 0..<(Self.width - 1) {
                let index = row * Self.width + column
                if Int(pixels[index]) > Int(pixels[index + 1]) + Self.edge { words[bit / 64] |= 1 << UInt64(bit % 64) }
                bit += 1
            }
        }
        self.words = words
    }

    /// 0 for the same picture, 1 for the opposite one.
    func distance(to other: PerceptualHash) -> Double {
        let bits = zip(words, other.words).reduce(0) { $0 + ($1.0 ^ $1.1).nonzeroBitCount }
        return Double(bits) / Double(Self.bitCount)
    }
}
