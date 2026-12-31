import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Size of the black shape in each phase. The window itself never resizes.
public enum NotchLayout {
    /// Room for the largest panel, the navigation pill below it and the spring's overshoot.
    public static let canvas = CGSize(width: 900, height: 740)

    /// Every screen has the same width, so going from one to another never moves the sides or the header.
    public static let panelWidth: CGFloat = 720
    /// How far a screen may stretch. See `NotchModel.fitPanel(height:)`.
    public static let panelHeights: ClosedRange<CGFloat> = 160...600

    /// The size a screen starts with.
    public static func size(for route: NotchRoute) -> CGSize {
        let height: CGFloat = switch route {
        case .home: 236
        case .onboarding: 330
        case .assistant, .meetings, .notes, .captures, .connections, .settings: 480
        }
        return CGSize(width: panelWidth, height: height)
    }

    /// - Parameter panelHeight: the height that the open screen asked for, instead of its usual one.
    public static func size(for phase: NotchPhase, notch: CGSize, panelHeight: CGFloat? = nil) -> CGSize {
        switch phase {
        case .disguised:
            notch
        case .compact:
            CGSize(width: notch.width + 2 * compactEarWidth, height: notch.height)
        case .peek(let peek):
            size(of: peek, notch: notch)
        case .expanded(let route):
            CGSize(width: panelWidth, height: panelHeight ?? size(for: route).height)
        }
    }

    private static func size(of peek: Peek, notch: CGSize) -> CGSize {
        let lines = lines(of: peek)
        return CGSize(
            width: max(380, notch.width + 160),
            height: notch.height + 52 + CGFloat(lines.title - 1) * 16
                + (peek.message.isEmpty ? 0 : 36 + CGFloat(max(lines.message - 2, 0)) * 14)
                + (peek.actions.isEmpty ? 0 : 40)
        )
    }

    /// Lines that the texts of a notice may take. Counted from the characters, on the generous side, because the
    /// notch gets its size before the text is laid out.
    public static func lines(of peek: Peek) -> (title: Int, message: Int) {
        func lines(_ text: String, perLine: Int, limit: Int) -> Int { min(max((text.count + perLine - 1) / perLine, 1), limit) }
        return (lines(peek.title, perLine: 32, limit: 2), lines(peek.message, perLine: 38, limit: 7))
    }

    public static let compactEarWidth: CGFloat = 64

    public static func radii(for phase: NotchPhase) -> (top: CGFloat, bottom: CGFloat) {
        switch phase {
        case .disguised, .compact: (6, 11)
        case .peek: (12, 24)
        case .expanded: (18, 28)
        }
    }
}
