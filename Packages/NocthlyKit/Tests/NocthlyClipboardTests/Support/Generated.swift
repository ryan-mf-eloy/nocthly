import Foundation

/// The same numbers every time.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

enum Letters {
    static let lower = "abcdefghijklmnopqrstuvwxyz", upper = "ABCDEFGHIJKLMNOPQRSTUVWXYZ", digits = "0123456789", hex = "0123456789abcdef"
    static let all = lower + upper + digits
}

/// Made up here, so that no key is ever written in a file.
func made(_ start: String, _ length: Int, of letters: String = Letters.all, seed: UInt64 = 1) -> String {
    var generator = SeededGenerator(seed)
    return start + String((0..<length).compactMap { _ in letters.randomElement(using: &generator) })
}

/// The first bytes of an image of 1200 by 800 pixels.
let samplePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13]) + Data("IHDR".utf8) + Data([0, 0, 0x04, 0xB0, 0, 0, 0x03, 0x20])
