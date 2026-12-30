/// A colour to look for in a capture. Colour management moves values a little, hence the tolerance.
nonisolated struct ProbeColor: Equatable, Sendable {
    var red: UInt8
    var green: UInt8
    var blue: UInt8

    static let tolerance = 48

    static let control = ProbeColor(red: 36, green: 232, blue: 118)
    static let sentinel = ProbeColor(red: 250, green: 36, blue: 182)

    func matches(red: UInt8, green: UInt8, blue: UInt8) -> Bool {
        abs(Int(self.red) - Int(red)) <= Self.tolerance
            && abs(Int(self.green) - Int(green)) <= Self.tolerance
            && abs(Int(self.blue) - Int(blue)) <= Self.tolerance
    }
}

/// How much of each probe window one capture shows.
nonisolated struct PixelCount: Equatable, Sendable {
    var control = 0
    var sentinel = 0

    init(control: Int = 0, sentinel: Int = 0) {
        self.control = control
        self.sentinel = sentinel
    }

    /// - Parameter pixels: 32-bit BGRA rows, the layout ScreenCaptureKit delivers. Rows may be padded.
    init(bgra pixels: UnsafeRawBufferPointer, width: Int, height: Int, bytesPerRow: Int) {
        guard width > 0, height > 0, bytesPerRow >= width * 4,
              pixels.count >= bytesPerRow * (height - 1) + width * 4 else { return }
        for row in 0..<height {
            for offset in stride(from: row * bytesPerRow, to: row * bytesPerRow + width * 4, by: 4) {
                let blue = pixels[offset], green = pixels[offset + 1], red = pixels[offset + 2]
                if ProbeColor.control.matches(red: red, green: green, blue: blue) {
                    control += 1
                } else if ProbeColor.sentinel.matches(red: red, green: green, blue: blue) {
                    sentinel += 1
                }
            }
        }
    }
}
