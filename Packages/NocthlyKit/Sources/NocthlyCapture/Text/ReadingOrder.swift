import CoreGraphics
import Foundation

/// A piece of recognised text and where it is, in pixels from the top left corner.
struct TextFragment: Hashable, Sendable {
    var text: String
    var frame: CGRect
}

/// Puts recognised fragments in the order a person would read them: columns one after the other, lines from top
/// to bottom, fragments of one line from left to right.
enum ReadingOrder {
    static func text(from fragments: [TextFragment]) -> String {
        let blocks = split(fragments.filter { !$0.text.isEmpty && $0.frame.height > 0 })
        return blocks.map(join).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    // MARK: Blocks

    /// Cuts the page along its white space: into columns when there is a clear gutter, otherwise at the largest
    /// vertical gap if it hides columns below or above it.
    private static func split(_ fragments: [TextFragment]) -> [[TextFragment]] {
        guard fragments.count > 1 else { return fragments.isEmpty ? [] : [fragments] }
        if let (left, right) = columns(in: fragments) { return split(left) + split(right) }
        guard let (above, below) = largestRowGap(in: fragments) else { return [fragments] }
        let upper = split(above)
        let lower = split(below)
        // The cut was only worth it if it separated something from a set of columns.
        return upper.count + lower.count > 2 ? upper + lower : [fragments]
    }

    private static func columns(in fragments: [TextFragment]) -> ([TextFragment], [TextFragment])? {
        let height = medianHeight(fragments)
        let sorted = fragments.sorted { $0.frame.minX < $1.frame.minX }
        var best: (gap: CGFloat, position: CGFloat)?
        var reach = sorted[0].frame.maxX
        for fragment in sorted.dropFirst() {
            let gap = fragment.frame.minX - reach
            if gap > height, gap > best?.gap ?? 0 { best = (gap, reach + gap / 2) }
            reach = max(reach, fragment.frame.maxX)
        }
        guard let best else { return nil }
        let left = fragments.filter { $0.frame.midX < best.position }
        let right = fragments.filter { $0.frame.midX >= best.position }
        // Short pieces side by side are a table or a form, which reads line by line.
        func isProse(_ side: [TextFragment]) -> Bool {
            side.count >= 3 && side.map(\.frame.width).reduce(0, +) / CGFloat(side.count) > height * 7
        }
        return isProse(left) && isProse(right) ? (left, right) : nil
    }

    private static func largestRowGap(in fragments: [TextFragment]) -> ([TextFragment], [TextFragment])? {
        let sorted = fragments.sorted { $0.frame.minY < $1.frame.minY }
        var best: (gap: CGFloat, index: Int)?
        var reach = sorted[0].frame.maxY
        for (index, fragment) in sorted.enumerated().dropFirst() {
            let gap = fragment.frame.minY - reach
            if gap > 0, gap > best?.gap ?? 0 { best = (gap, index) }
            reach = max(reach, fragment.frame.maxY)
        }
        return best.map { (Array(sorted[..<$0.index]), Array(sorted[$0.index...])) }
    }

    // MARK: Lines

    private static func join(_ fragments: [TextFragment]) -> String {
        let height = medianHeight(fragments)
        var output = ""
        var bottom: CGFloat?
        for row in rows(of: fragments) {
            let top = row.map(\.frame.minY).min() ?? 0
            if let bottom { output += top - bottom > height * 1.1 ? "\n\n" : "\n" }
            output += row.map(\.text).joined(separator: " ")
            bottom = row.map(\.frame.maxY).max()
        }
        return output
    }

    /// Fragments share a row when their centres are closer than half the height of the smaller one.
    private static func rows(of fragments: [TextFragment]) -> [[TextFragment]] {
        var rows: [[TextFragment]] = []
        for fragment in fragments.sorted(by: { $0.frame.midY < $1.frame.midY }) {
            if let last = rows.last?.last, abs(last.frame.midY - fragment.frame.midY) < min(last.frame.height, fragment.frame.height) / 2 {
                rows[rows.count - 1].append(fragment)
            } else {
                rows.append([fragment])
            }
        }
        return rows.map { $0.sorted { $0.frame.minX < $1.frame.minX } }
    }

    private static func medianHeight(_ fragments: [TextFragment]) -> CGFloat {
        let heights = fragments.map(\.frame.height).sorted()
        return heights.isEmpty ? 0 : heights[heights.count / 2]
    }
}
