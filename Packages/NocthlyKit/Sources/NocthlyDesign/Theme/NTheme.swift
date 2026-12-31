import SwiftUI

/// Colours, sizes and fonts. Views never spell out raw values.
public nonisolated enum NTheme {
    /// The numbers behind the colours.
    public enum Palette {
        public static let panel = NColorValue(white: 0)
        public static let textPrimary = NColorValue(white: 1)
        public static let textSecondary = NColorValue(white: 1, opacity: 0.6)
        public static let placeholder = NColorValue(white: 1, opacity: 0.5)
        public static let textTertiary = NColorValue(white: 1, opacity: 0.38)
        public static let surface = NColorValue(white: 1, opacity: 0.08)
        public static let surfaceActive = NColorValue(white: 1, opacity: 0.14)
        public static let line = NColorValue(white: 1, opacity: 0.13)
        public static let accent = NColorValue(red: 0x8B / 255, green: 0x7C / 255, blue: 1)
        public static let accentText = NColorValue(red: 0xB4 / 255, green: 0xAA / 255, blue: 1)
        public static let success = NColorValue(red: 0x34 / 255, green: 0xD3 / 255, blue: 0x99 / 255)
        public static let warning = NColorValue(red: 0xFB / 255, green: 0xBF / 255, blue: 0x24 / 255)
        public static let danger = NColorValue(red: 1, green: 0x73 / 255, blue: 0x73 / 255)
    }

    /// The faint ones with "Increase contrast" on.
    public enum IncreasedContrast {
        public static let textSecondary = NColorValue(white: 1, opacity: 0.85)
        public static let placeholder = NColorValue(white: 1, opacity: 0.7)
        public static let textTertiary = NColorValue(white: 1, opacity: 0.66)
        public static let surface = NColorValue(white: 1, opacity: 0.16)
        public static let surfaceActive = NColorValue(white: 1, opacity: 0.26)
        public static let line = NColorValue(white: 1, opacity: 0.5)
    }

    /// The hardware black of the panel.
    public static let panel = Palette.panel.color
    public static let textPrimary = Palette.textPrimary.color
    public static let textSecondary = Color(nsColor: Palette.textSecondary.platformColor(increased: IncreasedContrast.textSecondary))
    /// An example in an empty field. In some of them it is all that says what goes there.
    public static let placeholder = Color(nsColor: Palette.placeholder.platformColor(increased: IncreasedContrast.placeholder))
    /// Too faint for text that has to be read: timestamps, decoration.
    public static let textTertiary = Color(nsColor: Palette.textTertiary.platformColor(increased: IncreasedContrast.textTertiary))
    /// Text on a white primary button.
    public static let textOnLight = Palette.panel.color
    /// Only for controls and for objects such as a message or an event. Content lies on the panel itself.
    public static let surface = Color(nsColor: Palette.surface.platformColor(increased: IncreasedContrast.surface))
    /// Hovered or selected surface.
    public static let surfaceActive = Color(nsColor: Palette.surfaceActive.platformColor(increased: IncreasedContrast.surfaceActive))
    /// Pressed surface.
    public static let surfacePressed = NColorValue(white: 1, opacity: 0.18).color
    /// Opaque, for things that float over other content.
    public static let surfaceRaised = NColorValue(white: 0.085).color
    /// Levels that were not reached, on a line of the same colour as the panel.
    static let surfaceStep = NColorValue(white: 0.36).color
    public static let line = Color(nsColor: Palette.line.platformColor(increased: IncreasedContrast.line))
    /// Nocthly itself and what is live. Controls are white; other colours come from the content.
    public static let accent = Palette.accent.color
    /// A lighter accent for links and other text, readable on every surface.
    public static let accentText = Palette.accentText.color
    public static let success = Palette.success.color
    public static let warning = Palette.warning.color
    public static let danger = Palette.danger.color
    /// Behind a confirmation.
    public static let scrim = NColorValue(white: 0, opacity: 0.6).color

    public enum Radius {
        public static let panel: CGFloat = 26
        /// Menus and other things that float.
        public static let popover: CGFloat = 14
        /// Images, events, messages.
        public static let card: CGFloat = 12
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
        /// From the side of the panel to the content of every screen.
        public static let inset: CGFloat = 24
        /// The height of a row in a list.
        public static let row: CGFloat = 36
    }

    /// Shorthands of `NTextStyle`, for places that take a font. Use `nText(_:)` where a view is styled: it also sets
    /// the spacing between letters.
    public enum Fonts {
        public static let display = NTextStyle.display.font
        public static let heading = NTextStyle.heading.font
        public static let title = NTextStyle.title.font
        public static let headline = NTextStyle.label.font
        public static let label = NTextStyle.label.font
        public static let body = NTextStyle.body.font
        public static let reading = NTextStyle.reading.font
        public static let caption = NTextStyle.caption.font
        public static let captionStrong = NTextStyle.captionStrong.font
        public static let code = NTextStyle.code.font
        /// Digits that do not dance while they change.
        public static func number(_ size: CGFloat = 12.5, weight: NTypeface.Weight = .medium) -> Font {
            NTypeface.font(size, weight).monospacedDigit()
        }
        /// Symbols of the interface.
        public static func symbol(_ size: CGFloat = 13, weight: Font.Weight = .regular) -> Font {
            .system(size: size, weight: weight)
        }
    }

    /// Smallest clickable side.
    public static let minimumTarget: CGFloat = 28
    /// Half a point: one pixel on a Retina screen.
    public static let hairline: CGFloat = 0.5
}
