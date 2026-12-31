import CoreGraphics
import NocthlyCore

/// Outline of the black shape: what the springs interpolate and what clicks are tested against.
nonisolated struct NotchMetrics: Equatable, Sendable {
    /// Outer width, flares at the screen edge included.
    var width: CGFloat
    var height: CGFloat
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    init(width: CGFloat, height: CGFloat, topRadius: CGFloat, bottomRadius: CGFloat) {
        self.width = width
        self.height = height
        self.topRadius = topRadius
        self.bottomRadius = bottomRadius
    }

    init(phase: NotchPhase, notch: CGSize, isPhysical: Bool, panelHeight: CGFloat? = nil) {
        let size = NotchLayout.size(for: phase, notch: notch, panelHeight: panelHeight)
        let radii = NotchLayout.radii(for: phase)
        topRadius = radii.top
        bottomRadius = radii.bottom
        if phase == .disguised {
            // The flares stay inside the camera housing: one point outside it would give the app away.
            // Without a housing the shape waits, with no height, at the edge it drops from.
            width = size.width
            height = isPhysical ? size.height : 0
        } else {
            width = size.width + 2 * radii.top
            height = size.height
        }
    }

    /// Springs overshoot, and closing to nothing would otherwise ask for a negative size.
    var drawable: NotchMetrics {
        NotchMetrics(
            width: max(0, width), height: max(0, height),
            topRadius: max(0, topRadius), bottomRadius: max(0, bottomRadius)
        )
    }

    /// Width of the straight sides, where the content goes.
    var bodyWidth: CGFloat { max(0, width - 2 * topRadius) }
}
