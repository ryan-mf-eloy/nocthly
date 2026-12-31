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

    /// The closed notch with its bottom this far below its place: as it comes down it opens towards the panel.
    func dropped(by distance: CGFloat) -> NotchMetrics {
        guard distance > 0 else { return self }
        let open = NotchLayout.radii(for: .expanded(.home))
        // The corners are those of the panel early on, and the sides stay behind the bottom, which the fingers hold.
        let turn = min(distance / 40, 1), way = min(distance / PanelSwipe.reach, 1)
        return NotchMetrics(
            width: width + (NotchLayout.panelWidth - width) * 0.6 * way, height: height + distance,
            topRadius: topRadius + (open.top - topRadius) * turn, bottomRadius: bottomRadius + (open.bottom - bottomRadius) * turn
        )
    }

    /// The closed notch a couple of points larger, as a sign that there is something to pull.
    var swollen: NotchMetrics {
        NotchMetrics(width: width + 10, height: height + 3, topRadius: topRadius, bottomRadius: bottomRadius + 1)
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
