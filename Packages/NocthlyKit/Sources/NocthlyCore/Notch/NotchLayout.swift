import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Size of the black shape in each phase. The window itself never resizes.
public enum NotchLayout {
    /// Room for the largest panel, the navigation pill below it and the spring's overshoot.
    public static let canvas = CGSize(width: 900, height: 740)

    public static func size(for route: NotchRoute) -> CGSize {
        switch route {
        case .home: CGSize(width: 660, height: 232)
        case .assistant: CGSize(width: 640, height: 460)
        case .meetings: CGSize(width: 780, height: 480)
        case .notes: CGSize(width: 700, height: 500)
        case .captures: CGSize(width: 700, height: 440)
        case .connections: CGSize(width: 720, height: 480)
        case .settings: CGSize(width: 740, height: 500)
        case .onboarding: CGSize(width: 640, height: 440)
        }
    }

    public static func size(for phase: NotchPhase, notch: CGSize) -> CGSize {
        switch phase {
        case .disguised:
            notch
        case .compact:
            CGSize(width: notch.width + 2 * compactEarWidth, height: notch.height)
        case .peek(let peek):
            CGSize(
                width: max(380, notch.width + 160),
                height: notch.height + 52 + (peek.message.isEmpty ? 0 : 36) + (peek.actions.isEmpty ? 0 : 40)
            )
        case .expanded(let route):
            size(for: route)
        }
    }

    public static let compactEarWidth: CGFloat = 64

    public static func radii(for phase: NotchPhase) -> (top: CGFloat, bottom: CGFloat) {
        switch phase {
        case .disguised, .compact: (6, 11)
        case .peek: (12, 24)
        case .expanded: (18, 30)
        }
    }
}
