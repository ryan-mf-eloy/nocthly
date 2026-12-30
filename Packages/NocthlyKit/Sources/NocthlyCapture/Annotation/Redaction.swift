import Foundation

/// 8-bit premultiplied RGBA, top row first, no padding between rows.
struct PixelBuffer: Hashable, Sendable {
    let width: Int
    let height: Int
    var bytes: [UInt8]

    init(width: Int, height: Int, bytes: [UInt8]) {
        precondition(bytes.count == width * height * 4)
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    init(width: Int, height: Int) {
        self.init(width: width, height: height, bytes: [UInt8](repeating: 0, count: width * height * 4))
    }

    subscript(x: Int, y: Int) -> (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        let index = (y * width + x) * 4
        return (bytes[index], bytes[index + 1], bytes[index + 2], bytes[index + 3])
    }
}

/// Destroys the detail of an area. Blur and pixelate share the same first step: the area is reduced to a few
/// coarse, slightly randomised averages, and only those are drawn. A blur made by filtering alone, or a fine
/// mosaic, keeps enough information to guess the text back.
enum Redaction {
    /// Larger than one line of text on a Retina display, so that a cell never holds a single character.
    static let minimumCell = 28

    static func cellSize(width: Int, height: Int) -> Int {
        max(minimumCell, Int((Double(min(width, height)) / 8).rounded(.up)))
    }

    /// One pixel per cell: the average colour, quantised, with noise that depends only on `seed`.
    static func mosaic(of source: PixelBuffer, cell: Int, seed: UInt64) -> PixelBuffer {
        // Cells share the area evenly: a leftover sliver would be the average of too few pixels.
        let columns = max(1, source.width / cell)
        let rows = max(1, source.height / cell)
        var result = PixelBuffer(width: columns, height: rows)
        var noise = SplitMix64(state: seed)
        source.bytes.withUnsafeBufferPointer { input in
            for row in 0..<rows {
                for column in 0..<columns {
                    let xRange = column * source.width / columns..<(column + 1) * source.width / columns
                    let yRange = row * source.height / rows..<(row + 1) * source.height / rows
                    var red = 0, green = 0, blue = 0, alpha = 0
                    for y in yRange {
                        var index = (y * source.width + xRange.lowerBound) * 4
                        for _ in xRange {
                            red += Int(input[index])
                            green += Int(input[index + 1])
                            blue += Int(input[index + 2])
                            alpha += Int(input[index + 3])
                            index += 4
                        }
                    }
                    let count = xRange.count * yRange.count
                    let opacity = alpha / count
                    let shift = Int(noise.next() % 21) - 10
                    func blurred(_ sum: Int) -> UInt8 {
                        let level = 16
                        let coarse = (sum / count + level / 2) / level * level
                        return UInt8(min(opacity, max(0, coarse + shift)))
                    }
                    let output = (row * columns + column) * 4
                    result.bytes[output] = blurred(red)
                    result.bytes[output + 1] = blurred(green)
                    result.bytes[output + 2] = blurred(blue)
                    result.bytes[output + 3] = UInt8(opacity)
                }
            }
        }
        return result
    }

    /// Enlarges a mosaic with a quadratic B-spline, which gives the soft look of a blur without adding detail.
    static func smoothed(_ mosaic: PixelBuffer, width: Int, height: Int) -> PixelBuffer {
        func weights(_ position: Int, _ size: Int, _ cells: Int) -> [(cell: Int, weight: Double)] {
            let place = (Double(position) + 0.5) / Double(size) * Double(cells)
            let center = min(cells - 1, Int(place))
            let offset = place - Double(center) - 0.5
            let near = [0.5 * (0.5 - offset) * (0.5 - offset), 0.75 - offset * offset, 0.5 * (0.5 + offset) * (0.5 + offset)]
            return near.enumerated().map { (min(cells - 1, max(0, center - 1 + $0.offset)), $0.element) }
        }

        let columns = (0..<width).map { weights($0, width, mosaic.width) }
        // Horizontal pass first, on the few rows of the mosaic.
        var wide = [Double](repeating: 0, count: width * mosaic.height * 4)
        for y in 0..<mosaic.height {
            for x in 0..<width {
                for (cell, weight) in columns[x] {
                    let input = (y * mosaic.width + cell) * 4
                    let output = (y * width + x) * 4
                    for channel in 0..<4 { wide[output + channel] += weight * Double(mosaic.bytes[input + channel]) }
                }
            }
        }
        var result = PixelBuffer(width: width, height: height)
        for y in 0..<height {
            let rows = weights(y, height, mosaic.height)
            for index in 0..<width * 4 {
                var value = 0.0
                for (cell, weight) in rows { value += weight * wide[cell * width * 4 + index] }
                result.bytes[y * width * 4 + index] = UInt8(min(255, max(0, value.rounded())))
            }
        }
        return result
    }

    /// The same for every redraw of one annotation, and unknown to whoever receives the exported image.
    static func seed(for id: UUID) -> UInt64 {
        withUnsafeBytes(of: id.uuid) { bytes in
            bytes.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        }
    }
}

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
