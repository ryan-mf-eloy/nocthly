import NocthlyCore
import SwiftUI

/// Everything the background needs to follow the shape. While the shape moves, the size and radii are the
/// ones of the current frame.
public nonisolated struct NotchBackdrop: Equatable, Sendable {
    public var phase: NotchPhase
    /// Outer size of the shape, flares at the screen edge included.
    public var size: CGSize
    public var topRadius: CGFloat
    public var bottomRadius: CGFloat
    /// Size of the camera housing, or of the pill that stands for it.
    public var notchSize: CGSize
    public var hasPhysicalNotch: Bool
}

/// The views the app puts in the notch. The container only provides the shape, the movement and the places.
public struct NotchSlots {
    let background: (NotchBackdrop) -> AnyView
    let expanded: (NotchRoute) -> AnyView
    let navigation: (NotchRoute) -> AnyView
    let compactMiddle: (LiveActivity) -> AnyView
    let compactLeading: (LiveActivity) -> AnyView
    let compactTrailing: (LiveActivity) -> AnyView
    let peek: (Peek) -> AnyView

    /// - Parameters:
    ///   - background: fills the shape and is clipped by it. Not used while the notch is disguised.
    ///   - expanded: a screen, in the size `NotchLayout` gives its route. It covers the strip beside the
    ///     notch too, so only its sides are visible at `NotchModel.notchSize.height` from the top. Views of the
    ///     same tab keep their state when the route changes.
    ///   - navigation: floats below the panel, in its own size. Not shown during the first run.
    ///   - compactMiddle: under the camera, where nothing can be seen. Only for clicks.
    ///   - compactLeading: at the left of the notch, `NotchLayout.compactEarWidth` wide.
    ///   - compactTrailing: at the right of the notch, same width.
    ///   - peek: the notice, in the space below the notch.
    public init<Background: View, Expanded: View, Navigation: View, Middle: View, Leading: View, Trailing: View, Notice: View>(
        @ViewBuilder background: @escaping (NotchBackdrop) -> Background,
        @ViewBuilder expanded: @escaping (NotchRoute) -> Expanded,
        @ViewBuilder navigation: @escaping (NotchRoute) -> Navigation,
        @ViewBuilder compactMiddle: @escaping (LiveActivity) -> Middle = { _ in EmptyView() },
        @ViewBuilder compactLeading: @escaping (LiveActivity) -> Leading,
        @ViewBuilder compactTrailing: @escaping (LiveActivity) -> Trailing,
        @ViewBuilder peek: @escaping (Peek) -> Notice
    ) {
        self.background = { AnyView(background($0)) }
        self.expanded = { AnyView(expanded($0)) }
        self.navigation = { AnyView(navigation($0)) }
        self.compactMiddle = { AnyView(compactMiddle($0)) }
        self.compactLeading = { AnyView(compactLeading($0)) }
        self.compactTrailing = { AnyView(compactTrailing($0)) }
        self.peek = { AnyView(peek($0)) }
    }
}
