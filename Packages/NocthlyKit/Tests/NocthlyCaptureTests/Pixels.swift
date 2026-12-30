import CoreGraphics
import Foundation
import Testing
@testable import NocthlyCapture

/// Makes images for the tests and reads them back. Coordinates start at the top left corner.
struct Pixels {
    let buffer: PixelBuffer

    init(_ image: CGImage) throws {
        buffer = try #require(AnnotationRenderer.pixels(of: image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)))
    }

    static func image(width: Int, height: Int, color: (_ x: Int, _ y: Int) -> AnnotationColor) throws -> CGImage {
        var buffer = PixelBuffer(width: width, height: height)
        for y in 0..<height {
            for x in 0..<width {
                let color = color(x, y)
                let index = (y * width + x) * 4
                for (offset, value) in [color.red, color.green, color.blue].enumerated() {
                    buffer.bytes[index + offset] = UInt8((value * color.alpha * 255).rounded())
                }
                buffer.bytes[index + 3] = UInt8((color.alpha * 255).rounded())
            }
        }
        return try #require(AnnotationRenderer.image(from: buffer))
    }

    static func solid(width: Int, height: Int, _ color: AnnotationColor) throws -> CGImage {
        try image(width: width, height: height) { _, _ in color }
    }

    func isClose(to color: AnnotationColor, x: Int, y: Int, tolerance: Int = 4) -> Bool {
        let pixel = buffer[x, y]
        func near(_ value: UInt8, _ expected: Double) -> Bool { abs(Int(value) - Int((expected * color.alpha * 255).rounded())) <= tolerance }
        return near(pixel.red, color.red) && near(pixel.green, color.green) && near(pixel.blue, color.blue)
            && abs(Int(pixel.alpha) - Int((color.alpha * 255).rounded())) <= tolerance
    }

    func luminance(x: Int, y: Int) -> Double {
        let pixel = buffer[x, y]
        return 0.299 * Double(pixel.red) + 0.587 * Double(pixel.green) + 0.114 * Double(pixel.blue)
    }

    func count(in area: CGRect, where matches: (_ x: Int, _ y: Int) -> Bool) -> Int {
        var total = 0
        for y in Int(area.minY)..<Int(area.maxY) {
            for x in Int(area.minX)..<Int(area.maxX) where matches(x, y) { total += 1 }
        }
        return total
    }
}
