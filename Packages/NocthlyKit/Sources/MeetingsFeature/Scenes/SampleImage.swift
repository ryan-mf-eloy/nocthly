import Foundation

/// A drawn slide, so that scenes have an image of the screen without shipping one. Written as BMP, which needs no
/// encoder.
nonisolated struct SampleImage {
    private static let width = 640, height = 384
    private var pixels = [UInt8](repeating: 0, count: Self.width * Self.height * 3)

    private mutating func fill(x: Int, y: Int, width: Int, height: Int, _ color: (red: UInt8, green: UInt8, blue: UInt8)) {
        for row in max(y, 0)..<min(y + height, Self.height) {
            for column in max(x, 0)..<min(x + width, Self.width) {
                let start = (row * Self.width + column) * 3
                pixels[start] = color.blue
                pixels[start + 1] = color.green
                pixels[start + 2] = color.red
            }
        }
    }

    /// A white slide with a title and falling bars.
    static func chart(bars: [Int], accent: (red: UInt8, green: UInt8, blue: UInt8)) -> Data {
        var image = SampleImage()
        image.fill(x: 0, y: 0, width: width, height: height, (246, 246, 249))
        image.fill(x: 48, y: 44, width: 250, height: 20, (36, 36, 44))
        image.fill(x: 48, y: 78, width: 160, height: 10, (170, 170, 182))
        for (index, value) in bars.enumerated() {
            let isLast = index == bars.count - 1
            image.fill(x: 48 + index * 92, y: 336 - value, width: 60, height: value, isLast ? accent : (206, 206, 218))
        }
        image.fill(x: 48, y: 337, width: 544, height: 2, (190, 190, 202))
        return image.bitmap
    }

    private var bitmap: Data {
        func bytes(_ value: Int, _ count: Int) -> [UInt8] { (0..<count).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }
        var data = Data("BM".utf8)
        data.append(contentsOf: bytes(54 + pixels.count, 4) + bytes(0, 4) + bytes(54, 4))
        // A negative height means that the first row is the top one.
        data.append(contentsOf: bytes(40, 4) + bytes(Self.width, 4) + bytes(-Self.height, 4) + bytes(1, 2) + bytes(24, 2))
        data.append(contentsOf: bytes(0, 4) + bytes(pixels.count, 4) + bytes(2835, 4) + bytes(2835, 4) + bytes(0, 4) + bytes(0, 4))
        data.append(contentsOf: pixels)
        return data
    }
}
