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

/// The room around the words of a row in a floating list.
nonisolated enum PopupRow {
    static let listPadding: CGFloat = 5
    static let padding: CGFloat = 10
    static let symbol: CGFloat = 16
    static let spacing: CGFloat = 10
    /// The least between the title and what is at the other end, or the end itself.
    static let gap: CGFloat = 8

    /// What a row needs to show all of it.
    static func width(title: CGFloat, hint: CGFloat?) -> CGFloat {
        (listPadding + padding) * 2 + symbol + spacing + title + spacing + gap + (hint.map { spacing + $0 } ?? 0)
    }
}

/// Where a strip of buttons goes: over the text it is about, below it when the top is near, and always in sight. Or the
/// other way round, for one that waits long enough to be in the way of the text above, such as the title.
nonisolated enum StripPlacement {
    /// - Parameter anchor: `nil` is the whole text, which has its strip at the bottom.
    static func origin(of size: CGSize, anchor: CGRect?, in bounds: CGSize, prefersBelow: Bool = false) -> CGPoint {
        let right = max(bounds.width - size.width, 0)
        let bottom = max(bounds.height - PopupPlacement.margin - size.height, 0)
        guard let anchor else { return CGPoint(x: right / 2, y: bottom) }
        let above = anchor.minY - PopupPlacement.gap - size.height, below = anchor.maxY + PopupPlacement.gap
        let isAbove = above >= 0 && !(prefersBelow && below >= 0 && below <= bottom)
        let y = min(isAbove ? above : max(below, 0), bottom)
        return CGPoint(x: min(max(anchor.midX - size.width / 2, 0), right), y: y)
    }
}

/// The shape of a stretch of text on screen.
nonisolated enum TextRows {
    /// At most three rectangles: the rest of the first line, the lines between, and the start of the last.
    /// - Parameters:
    ///   - first: the first character.
    ///   - last: the last one.
    ///   - width: of the text.
    static func rects(first: CGRect, last: CGRect, width: CGFloat) -> [CGRect] {
        guard last.midY > first.maxY else {
            let left = min(first.minX, last.minX)
            return [CGRect(x: left, y: first.minY, width: max(last.maxX, first.maxX) - left, height: max(first.height, last.height))]
        }
        let gap = last.minY - first.maxY
        // The space between two lines that follow each other is not a line of its own.
        let hasMiddle = gap >= first.height
        var rects = [CGRect(
            x: first.minX, y: first.minY, width: max(width - first.minX, 0), height: first.height + (hasMiddle ? 0 : max(gap, 0))
        )]
        if hasMiddle { rects.append(CGRect(x: 0, y: first.maxY, width: width, height: gap)) }
        rects.append(CGRect(x: 0, y: last.minY, width: last.maxX, height: last.height))
        return rects
    }

    /// Has the rows that end inside a wider neighbour go a little into it, so that rounded corners only show outside.
    static func joined(_ rects: [CGRect], overlap: CGFloat) -> [CGRect] {
        var result = rects
        for index in rects.indices.dropLast() where abs(rects[index + 1].minY - rects[index].maxY) < 1 {
            let above = rects[index], below = rects[index + 1]
            if spans(below, above) {
                result[index].size.height += overlap
            } else if spans(above, below) {
                result[index + 1].origin.y -= overlap
                result[index + 1].size.height += overlap
            }
        }
        return result
    }

    private static func spans(_ wide: CGRect, _ narrow: CGRect) -> Bool { wide.minX < narrow.minX + 0.5 && wide.maxX > narrow.maxX - 0.5 }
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
