import CoreGraphics
import NocthlyCore

/// Where the guide stands. Everything is in the coordinates of AppKit: points from the bottom left of the main display.
nonisolated enum GuideGeometry {
    /// Where the card is, seen from the list with the switches.
    enum Side: Hashable, Sendable { case right, left, below, over }

    struct Place: Hashable, Sendable {
        var card: CGRect
        var side: Side
    }

    static let gap: CGFloat = 14
    /// The list starts below the title bar and the explanation of the page.
    static let listTop: CGFloat = 116
    /// What macOS gives to the list of sections, at the left of the window.
    static let sidebar: CGFloat = 206

    /// The list of windows counts from the top left of the main display, y down.
    static func flipped(_ frame: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: mainHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    /// The main window of an app: the largest one. Its menus, tooltips and pickers do not count.
    static func mainWindow(of owner: Int32, in windows: [ScreenWindow]) -> ScreenWindow? {
        windows
            .filter { $0.owner == owner && $0.layer == 0 && $0.alpha > 0 && $0.frame.width > 320 && $0.frame.height > 240 }
            .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// The display most of a window is on.
    static func screen(of window: CGRect, among screens: [CGRect]) -> CGRect? {
        func shared(_ screen: CGRect) -> CGFloat {
            let common = screen.intersection(window)
            return common.isNull ? 0 : common.width * common.height
        }
        return screens.max { shared($0) < shared($1) }
    }

    /// Beside the window, level with its list. Where there is no room at the sides, below it, and as the last resort
    /// over the sidebar: never over the switches.
    /// - Parameter area: what can be used of the display.
    static func place(_ card: CGSize, beside window: CGRect, in area: CGRect) -> Place {
        let y = min(max(window.maxY - listTop - card.height, area.minY), area.maxY - card.height)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x.rounded(), y: y.rounded(), width: card.width, height: card.height) }

        if window.maxX + gap + card.width <= area.maxX { return Place(card: at(window.maxX + gap, y), side: .right) }
        if window.minX - gap - card.width >= area.minX { return Place(card: at(window.minX - gap - card.width, y), side: .left) }
        if window.minY - gap - card.height >= area.minY {
            return Place(card: at(min(max(window.midX - card.width / 2, area.minX), area.maxX - card.width), window.minY - gap - card.height), side: .below)
        }
        return Place(card: at(max(window.minX + sidebar - card.width, area.minX), max(window.minY + gap, area.minY)), side: .over)
    }

    /// Small, in the middle of the notch: where the card comes from and goes back to.
    static func nest(_ card: CGSize, notch: CGRect) -> CGRect {
        CGRect(x: (notch.midX - card.width / 2).rounded(), y: (notch.midY - card.height / 2).rounded(), width: card.width, height: card.height)
    }
}
