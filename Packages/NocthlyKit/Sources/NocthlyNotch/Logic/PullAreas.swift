import CoreGraphics
import NocthlyCore

/// Where on the screens two fingers down open the panel, while it is closed.
nonisolated struct PullAreas: Equatable, Sendable {
    struct Screen: Equatable, Sendable {
        var id: UInt32
        var notch: NotchGeometry
    }

    /// Exactly the camera housing. No menu can be there, so a window may take what happens on it.
    private(set) var housing: CGRect?
    /// The middle of the menu bar on screens without one. There may be menus there, so it is only watched.
    private(set) var pills: [CGRect] = []

    init() {}

    /// - Parameters:
    ///   - shown: the screen the closed notch is on.
    ///   - width: of what is drawn there, which is wider than the notch during an activity.
    ///   - followsPointer: the panel opens on the screen with the pointer, whichever it is.
    init(screens: [Screen], shown: UInt32?, width: CGFloat, followsPointer: Bool) {
        let reachable = followsPointer ? screens : screens.filter { $0.id == shown }
        let housings = reachable.filter(\.notch.isPhysical)
        // Rounded inwards: a point beside the housing belongs to the menu bar.
        housing = (housings.first { $0.id == shown } ?? housings.first).map { screen in
            let frame = screen.notch.frame(width: screen.notch.size.width)
            let left = frame.minX.rounded(.up), right = frame.maxX.rounded(.down), bottom = frame.minY.rounded(.up)
            return CGRect(x: left, y: bottom, width: right - left, height: frame.maxY - bottom)
        }
        pills = reachable.filter { !$0.notch.isPhysical }.map { screen in
            screen.notch.frame(width: screen.id == shown ? max(screen.notch.size.width, width) : screen.notch.size.width)
        }
    }

    func isOverPill(_ point: CGPoint) -> Bool {
        // The topmost row of a screen reports y == maxY.
        pills.contains { point.x >= $0.minX && point.x < $0.maxX && point.y > $0.minY && point.y <= $0.maxY }
    }

    /// Whether nothing else moves with fingers over a window of this level: the menu bar, what is part of it, or the
    /// desktop. An app in full screen lies there itself, and what it shows would scroll along.
    static func isFree(level: Int, menuBar: ClosedRange<Int>) -> Bool { level < 0 || menuBar.contains(level) }
}

nonisolated extension NotchGeometry {
    fileprivate func frame(width: CGFloat) -> CGRect {
        CGRect(x: centerX - width / 2, y: topY - size.height, width: width, height: size.height)
    }
}
