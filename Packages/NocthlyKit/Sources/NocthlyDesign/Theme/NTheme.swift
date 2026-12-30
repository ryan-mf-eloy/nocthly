import SwiftUI

/// Colours, sizes and fonts. Views never spell out raw values.
public nonisolated enum NTheme {
    /// The numbers behind the colours.
    public enum Palette {
        public static let panel = NColorValue(white: 0)
        public static let textPrimary = NColorValue(white: 1)
        public static let textSecondary = NColorValue(white: 1, opacity: 0.62)
        public static let textTertiary = NColorValue(white: 1, opacity: 0.38)
        public static let surface = NColorValue(white: 1, opacity: 0.07)
        public static let surfaceActive = NColorValue(white: 1, opacity: 0.13)
        public static let line = NColorValue(white: 1, opacity: 0.09)
        public static let accent = NColorValue(red: 0x8B / 255, green: 0x7C / 255, blue: 1)
        public static let accentText = NColorValue(red: 0xB4 / 255, green: 0xAA / 255, blue: 1)
        public static let success = NColorValue(red: 0x34 / 255, green: 0xD3 / 255, blue: 0x99 / 255)
        public static let warning = NColorValue(red: 0xFB / 255, green: 0xBF / 255, blue: 0x24 / 255)
        public static let danger = NColorValue(red: 1, green: 0x6B / 255, blue: 0x6B / 255)
    }

    /// The hardware black of the panel.
    public static let panel = Palette.panel.color
    public static let textPrimary = Palette.textPrimary.color
    public static let textSecondary = Palette.textSecondary.color
    /// Too faint for text that has to be read: placeholders, timestamps, decoration.
    public static let textTertiary = Palette.textTertiary.color
    /// Text on a white primary button.
    public static let textOnLight = Palette.panel.color
    public static let surface = Palette.surface.color
    /// Hovered or selected surface.
    public static let surfaceActive = Palette.surfaceActive.color
    /// Pressed surface.
    public static let surfacePressed = NColorValue(white: 1, opacity: 0.18).color
    /// Opaque version of a card, for things that float over other content.
    public static let surfaceRaised = NColorValue(white: 0.11).color
    public static let line = Palette.line.color
    /// For fills, borders and icons.
    public static let accent = Palette.accent.color
    /// A lighter accent for links and other text, readable on every surface.
    public static let accentText = Palette.accentText.color
    public static let success = Palette.success.color
    public static let warning = Palette.warning.color
    public static let danger = Palette.danger.color
    /// Behind a confirmation.
    public static let scrim = NColorValue(white: 0, opacity: 0.6).color

    public enum Radius {
        public static let panel: CGFloat = 30
        public static let card: CGFloat = 16
        public static let control: CGFloat = 10
        public static let small: CGFloat = 6
    }

    /// Every distance is a multiple of 4.
    public enum Space {
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
        public static let xl: CGFloat = 20
        public static let xxl: CGFloat = 24
        public static let xxxl: CGFloat = 32
    }

    public enum Fonts {
        /// 22 semibold: first run and big numbers.
        public static let display = Font.system(size: 22, weight: .semibold)
        /// 15 semibold: screen and card titles.
        public static let title = Font.system(size: 15, weight: .semibold)
        /// 13 semibold: titles inside a card.
        public static let headline = Font.system(size: 13, weight: .semibold)
        /// 13 medium: rows and buttons.
        public static let label = Font.system(size: 13, weight: .medium)
        /// 13 regular.
        public static let body = Font.system(size: 13)
        /// 11 regular: subtitles, times, help.
        public static let caption = Font.system(size: 11)
        /// 11 semibold: section headers and tags.
        public static let captionStrong = Font.system(size: 11, weight: .semibold)
        /// 12 monospaced: code.
        public static let code = Font.system(size: 12, design: .monospaced)
        /// Digits that do not dance while they change.
        public static func number(_ size: CGFloat = 13, weight: Font.Weight = .medium) -> Font {
            Font.system(size: size, weight: weight).monospacedDigit()
        }
    }

    /// Smallest clickable side.
    public static let minimumTarget: CGFloat = 28
}
