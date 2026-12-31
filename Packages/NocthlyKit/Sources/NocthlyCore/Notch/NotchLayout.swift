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
        let title = CGFloat(lines.title) * 18
        let message = CGFloat(lines.message) * (peek.leadsWithMessage ? 19 : 15)
        return CGSize(
            width: max(peek.leadsWithMessage ? 480 : 400, notch.width + 200),
            height: notch.height + 8 + max(title + message + (message > 0 ? 3 : 0), 28) + (peek.actions.isEmpty ? 0 : 40) + 18
        )
    }

    /// Lines that the texts of a notice may take. Counted from the characters, on the generous side, because the
    /// notch gets its size before the text is laid out.
    public static func lines(of peek: Peek) -> (title: Int, message: Int) {
        func lines(_ text: String, perLine: Int, limit: Int) -> Int { min((text.count + perLine - 1) / perLine, limit) }
        return (
            max(lines(peek.title, perLine: peek.leadsWithMessage ? 50 : 34, limit: 2), 1),
            lines(peek.message, perLine: 42, limit: peek.leadsWithMessage ? 7 : 3)
        )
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
