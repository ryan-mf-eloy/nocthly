import CoreGraphics
import Foundation

/// An sRGB colour without any drawing framework.
public struct AnnotationColor: Codable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// `0xRRGGBB`
    public init(hex: UInt32, alpha: Double = 1) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255, alpha: alpha
        )
    }

    public static let red = AnnotationColor(hex: 0xFF3B30)
    public static let orange = AnnotationColor(hex: 0xFF9500)
    public static let yellow = AnnotationColor(hex: 0xFFCC00)
    public static let green = AnnotationColor(hex: 0x34C759)
    public static let blue = AnnotationColor(hex: 0x0A84FF)
    public static let purple = AnnotationColor(hex: 0xAF52DE)
    public static let white = AnnotationColor(hex: 0xFFFFFF)
    public static let black = AnnotationColor(hex: 0x000000)

    /// What the colour picker offers.
    public static let palette: [AnnotationColor] = [.red, .orange, .yellow, .green, .blue, .purple, .white, .black]

    /// Black or white, whichever reads better on top of this colour.
    public var contrasting: AnnotationColor {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        return luminance > 0.36 ? .black : .white
    }
}

/// Lengths are in pixels of the base image.
public struct AnnotationStyle: Codable, Hashable, Sendable {
    public var color: AnnotationColor
    public var lineWidth: CGFloat
    /// Text height; also sets the size of numbered steps.
    public var fontSize: CGFloat
    /// Fills rectangles and ellipses, and puts text on a coloured label.
    public var isFilled: Bool

    public init(color: AnnotationColor = .red, lineWidth: CGFloat = 4, fontSize: CGFloat = 20, isFilled: Bool = false) {
        self.color = color
        self.lineWidth = lineWidth
        self.fontSize = fontSize
        self.isFilled = isFilled
    }

    /// The default look, with the same apparent size on every display density.
    public static func standard(scale: CGFloat, color: AnnotationColor = .red) -> AnnotationStyle {
        AnnotationStyle(color: color, lineWidth: 4 * scale, fontSize: 20 * scale)
    }
}
