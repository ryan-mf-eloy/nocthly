import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where a floating list goes, inside the visible part of the editor.
nonisolated struct PopupPlacement: Hashable, Sendable {
    var frame: CGRect
    var isAbove: Bool

    static let gap: CGFloat = 6
    static let margin: CGFloat = 8

    /// - Parameters:
    ///   - size: what the list would like to have.
    ///   - anchor: the character it belongs to.
    init(size: CGSize, anchor: CGRect, bounds: CGSize) {
        let below = bounds.height - Self.margin - (anchor.maxY + Self.gap)
        let above = anchor.minY - Self.gap - Self.margin
        // Below while it fits, or while there is no better place.
        isAbove = size.height > below && above > below
        let height = max(min(size.height, isAbove ? above : below), 0)
        let width = max(min(size.width, bounds.width - Self.margin * 2), 0)
        let x = max(min(anchor.minX, bounds.width - Self.margin - width), Self.margin)
        frame = CGRect(x: x, y: isAbove ? anchor.minY - Self.gap - height : anchor.maxY + Self.gap, width: width, height: height)
    }
}

/// How much of the text is hidden above and below, for the soft edges and the indicator.
nonisolated struct ScrollExtent: Hashable, Sendable {
    var offset: CGFloat = 0
    var content: CGFloat = 0
    var container: CGFloat = 0

    private var overflow: CGFloat { max(content - container, 0) }

    /// 0 at the start, 1 once `length` points are hidden.
    func topFade(length: CGFloat) -> Double { Self.fade(offset, length) }
    func bottomFade(length: CGFloat) -> Double { Self.fade(overflow - offset, length) }

    /// `nil` when everything fits.
    var thumb: (position: CGFloat, length: CGFloat)? {
        guard overflow > 1, container > 0 else { return nil }
        let length = min(max(container * container / content, 24), container)
        return (min(max(offset / overflow, 0), 1) * (container - length), length)
    }

    private static func fade(_ hidden: CGFloat, _ length: CGFloat) -> Double {
        length > 0 ? min(max(Double(hidden / length), 0), 1) : 0
    }
}

nonisolated enum PictureSize {
    static let maximum = CGSize(width: 480, height: 280)
    /// What an image that was not found takes.
    static let missing = CGSize(width: 200, height: 72)

    /// The size on screen of an image: never enlarged, and never wider than the text.
    static func fit(_ size: CGSize, width: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0 else { return missing }
        let scale = min(1, min(maximum.width, max(width, 1)) / size.width, maximum.height / size.height)
        return CGSize(width: (size.width * scale).rounded(), height: max((size.height * scale).rounded(), 1))
    }
}

nonisolated enum LinkClick {
    /// Whether a click opens a link or puts the caret in it.
    /// - Parameter caretLine: `nil` when the text does not have the keyboard.
    static func opens(isCommand: Bool, isEditable: Bool, caretLine: Int?, line: Int) -> Bool {
        isCommand || !isEditable || caretLine != line
    }
}
