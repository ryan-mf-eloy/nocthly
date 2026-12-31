import AppKit
import SwiftUI

/// An sRGB colour as plain numbers, so contrast can be computed and tested without a screen.
public nonisolated struct NColorValue: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var opacity: Double

    public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }

    public init(white: Double, opacity: Double = 1) {
        self.init(red: white, green: white, blue: white, opacity: opacity)
    }

    /// Accepts "#RGB", "#RRGGBB" and "#RRGGBBAA", with or without "#".
    public init?(hex: String) {
        var digits = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        guard digits.count == 6 || digits.count == 8, let value = UInt64(digits, radix: 16) else { return nil }
        let rgba = digits.count == 8 ? value : value << 8 | 0xFF
        func channel(_ shift: UInt64) -> Double { Double(rgba >> shift & 0xFF) / 255 }
        self.init(red: channel(24), green: channel(16), blue: channel(8), opacity: channel(0))
    }

    /// This colour or, while the person asks macOS for more contrast, a stronger one. AppKit gives every dark view the
    /// high contrast appearance then, so what is on screen changes by itself.
    public func platformColor(increased: NColorValue) -> NSColor {
        NSColor(name: nil) { @Sendable appearance in
            let color = shown(increased: increased, in: appearance.bestMatch(from: [.darkAqua, .accessibilityHighContrastDarkAqua]))
            return NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.opacity)
        }
    }

    func shown(increased: NColorValue, in appearance: NSAppearance.Name?) -> NColorValue {
        appearance == .accessibilityHighContrastDarkAqua ? increased : self
    }

    public var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity) }

    public func withOpacity(_ opacity: Double) -> NColorValue {
        NColorValue(red: red, green: green, blue: blue, opacity: opacity)
    }

    /// The opaque colour seen when this one is drawn over an opaque background.
    public func over(_ background: NColorValue) -> NColorValue {
        background.mixed(with: self, by: opacity)
    }

    /// Channel-wise mix. The result is opaque.
    public func mixed(with other: NColorValue, by fraction: Double) -> NColorValue {
        func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * fraction }
        return NColorValue(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue))
    }

    /// WCAG relative luminance, ignoring opacity.
    public var luminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG contrast ratio against an opaque background, from 1 to 21.
    public func contrast(on background: NColorValue) -> Double {
        let front = over(background).luminance
        let back = background.luminance
        return (max(front, back) + 0.05) / (min(front, back) + 0.05)
    }

    /// The same hue, lightened just enough to be read as text on the panel.
    public func readable(on background: NColorValue = NColorValue(white: 0), minimum: Double = 4.5) -> NColorValue {
        for step in 0...20 {
            let candidate = withOpacity(1).mixed(with: NColorValue(white: 1), by: Double(step) / 20)
            if candidate.contrast(on: background) >= minimum { return candidate }
        }
        return NColorValue(white: 1)
    }
}

nonisolated extension Color {
    /// "#RGB", "#RRGGBB" or "#RRGGBBAA"; `nil` when the text is not a colour.
    public init?(hex: String) {
        guard let value = NColorValue(hex: hex) else { return nil }
        self = value.color
    }

    /// A colour that comes from outside (a calendar, a label), lightened when it would be too dark to read as text.
    public static func readable(hex: String, or fallback: Color = NTheme.accent) -> Color {
        NColorValue(hex: hex)?.readable(on: NColorValue(white: 0.13)).color ?? fallback
    }
}
