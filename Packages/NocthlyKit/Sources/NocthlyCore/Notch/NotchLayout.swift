import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Size of the black shape in each phase. The window itself never resizes.
public enum NotchLayout {
    /// Room for the largest panel, the navigation pill below it and the spring's overshoot.
    public static let canvas = CGSize(width: 900, height: 740)

    /// Every screen has the same width, so going from one to another never moves the sides or the header.
    public static let panelWidth: CGFloat = 680
    /// How far a screen may stretch. See `NotchModel.fitPanel(height:)`.
    public static let panelHeights: ClosedRange<CGFloat> = 140...580

    /// The size a screen starts with.
    public static func size(for route: NotchRoute) -> CGSize {
        let height: CGFloat = switch route {
        case .home: 216
        case .onboarding: 310
        case .player: 260
        case .assistant, .meetings, .notes, .captures, .clipboard, .connections, .settings, .projects: 440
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

    /// The height of the picture in a notice that has one.
    public static let noticePicture: CGFloat = 108
    /// The side of the cover in the notice of a new track, and its distance from the edges.
    public static let noticeCover: CGFloat = 44
    public static let noticeCoverInset: CGFloat = 14

    /// The line of an event that is coming, and its distance from the bottom.
    public static let noticeLine: CGFloat = 28
    public static let noticeLineInset: CGFloat = 8

    private static func size(of peek: Peek, notch: CGSize) -> CGSize {
        if peek.isTrack { return CGSize(width: max(330, notch.width + 130), height: notch.height + 6 + noticeCover + noticeCoverInset) }
        if peek.event != nil { return CGSize(width: max(320, notch.width + 130), height: notch.height + 4 + noticeLine + noticeLineInset) }
        if peek.picture != nil { return CGSize(width: max(380, notch.width + 190), height: notch.height + 8 + noticePicture + 16) }
        let lines = lines(of: peek)
        let title = CGFloat(lines.title) * 17
        let message = CGFloat(lines.message) * (peek.leadsWithMessage ? 18 : 15)
        return CGSize(
            width: max(peek.leadsWithMessage ? 450 : 380, notch.width + 190),
            height: notch.height + 8 + max(title + message + (message > 0 ? 3 : 0), 28) + (peek.actions.isEmpty ? 0 : 38) + 16
        )
    }

    /// Lines that the texts of a notice may take. Counted from the characters, on the generous side, because the
    /// notch gets its size before the text is laid out.
    public static func lines(of peek: Peek) -> (title: Int, message: Int) {
        func lines(_ text: String, perLine: Int, limit: Int) -> Int { min((text.count + perLine - 1) / perLine, limit) }
        return (
            max(lines(peek.title, perLine: peek.leadsWithMessage ? 48 : 33, limit: 2), 1),
            lines(peek.message, perLine: 41, limit: peek.leadsWithMessage ? 7 : 3)
        )
    }

    public static let compactEarWidth: CGFloat = 60

    public static func radii(for phase: NotchPhase) -> (top: CGFloat, bottom: CGFloat) {
        switch phase {
        case .disguised, .compact: (6, 11)
        case .peek: (11, 22)
        case .expanded: (16, 26)
        }
    }
}
