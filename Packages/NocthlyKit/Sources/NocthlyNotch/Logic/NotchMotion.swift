import Foundation
import NocthlyCore

/// Which movement takes the notch from one phase to the next.
nonisolated enum NotchMotion: CaseIterable, Sendable {
    case open, close, route, compact
    /// The open screen changes height.
    case fit
    /// Replaces every spring when motion is reduced.
    case fade

    static let fadeDuration: TimeInterval = 0.15
    /// The shape moves first, then the content appears in it.
    static let contentDelay: TimeInterval = 0.06
    /// Short enough for the content to be gone well before the shape is closed.
    static let contentExit: TimeInterval = 0.12

    var spring: (response: Double, damping: Double)? {
        switch self {
        case .open: (0.42, 0.78)
        case .close: (0.34, 0.92)
        case .route: (0.38, 0.86)
        case .compact: (0.40, 0.74)
        case .fit: (0.32, 0.9)
        case .fade: nil
        }
    }

    /// When nothing moves any more: the envelope of the spring is below 0.2% of the distance.
    var settleTime: TimeInterval {
        guard let spring else { return Self.fadeDuration + 0.05 }
        return 6.3 * spring.response / (2 * .pi * spring.damping) + 0.08
    }

    /// `nil` when the shape stays as it is and only the content changes inside it.
    static func between(_ old: NotchPhase, _ new: NotchPhase, reducesMotion: Bool) -> NotchMotion? {
        guard old != new else { return nil }
        let motion: NotchMotion? = switch (old, new) {
        case (.expanded, .expanded): old.contentKey == new.contentKey ? nil : .route
        case (_, .expanded): .open
        case (.expanded, _), (_, .disguised): .close
        case (.compact, .compact): old.contentKey == new.contentKey ? nil : .compact
        default: .compact
        }
        return motion.map { reducesMotion ? .fade : $0 }
    }

    /// 1 when the new screen is further right in the navigation bar, -1 when it is further left, 0 for anything else.
    static func direction(from old: NotchPhase, to new: NotchPhase) -> CGFloat {
        guard case .expanded(let from) = old, case .expanded(let to) = new else { return 0 }
        let tabs = NotchRoute.Tab.allCases
        guard let start = from.tab.flatMap(tabs.firstIndex(of:)), let end = to.tab.flatMap(tabs.firstIndex(of:)) else { return 0 }
        return CGFloat((end - start).signum())
    }
}

/// Identity of what is drawn inside the shape. Content is replaced only when this changes.
nonisolated enum NotchContentKey: Hashable, Sendable {
    case nothing
    case activity(Int)
    case peek(UUID)
    /// `nil` is the first-run flow, which belongs to no tab.
    case tab(NotchRoute.Tab?)
}

nonisolated extension NotchPhase {
    var contentKey: NotchContentKey {
        switch self {
        case .disguised: .nothing
        case .compact(let activity): .activity(activity.priority)
        case .peek(let peek): .peek(peek.id)
        case .expanded(let route): .tab(route.tab)
        }
    }

    var isExpanded: Bool {
        if case .expanded = self { true } else { false }
    }

    var hasNavigation: Bool {
        if case .expanded(let route) = self { route.tab != nil } else { false }
    }
}
