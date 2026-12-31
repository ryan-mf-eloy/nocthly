import CoreGraphics
import NocthlyCapture
import NocthlyCore

/// Pictures in rows that reach both edges, each at its own proportions.
nonisolated enum Mosaic {
    struct Row: Hashable {
        /// Positions of the pictures in the row.
        var items: Range<Int>
        var widths: [CGFloat]
        var height: CGFloat
    }

    static let spacing: CGFloat = 6
    /// What a row tries to be: about three pictures of a screen side by side.
    static let height: CGFloat = 132
    /// Beyond these a picture is cut. It would be a sliver, or push everything else out of its row.
    static let ratios: ClosedRange<CGFloat> = 0.9...2.6

    static func ratio(of item: CaptureItem) -> CGFloat {
        guard item.pixelWidth > 0, item.pixelHeight > 0 else { return 1.6 }
        return min(max(CGFloat(item.pixelWidth) / CGFloat(item.pixelHeight), ratios.lowerBound), ratios.upperBound)
    }

    static func rows(_ ratios: [CGFloat], width: CGFloat, height target: CGFloat = height) -> [Row] {
        var rows: [Row] = []
        var start = 0
        var sum: CGFloat = 0
        /// The height at which pictures with these proportions fill the width.
        func filling(_ sum: CGFloat, _ count: Int) -> CGFloat { (width - spacing * CGFloat(count - 1)) / sum }
        for (index, ratio) in ratios.enumerated() {
            let count = index - start + 1
            let tall = count > 1 ? filling(sum, count - 1) : .infinity
            let low = filling(sum + ratio, count)
            guard low <= target else {
                sum += ratio
                continue
            }
            // The row is full with this picture or without it, whichever is closer to the height wanted.
            if tall - target < target - low {
                rows.append(row(ratios[start..<index], height: tall, fills: width))
                start = index
                sum = ratio
            } else {
                rows.append(row(ratios[start...index], height: low, fills: width))
                start = index + 1
                sum = 0
            }
        }
        if start < ratios.count {
            // The last row keeps its size, unless it is almost full.
            let height = filling(sum, ratios.count - start)
            let isAlmostFull = height <= target * 1.18
            rows.append(row(ratios[start...], height: isAlmostFull ? height : target, fills: isAlmostFull ? width : nil))
        }
        return rows
    }

    private static func row(_ ratios: ArraySlice<CGFloat>, height: CGFloat, fills width: CGFloat?) -> Row {
        let height = height.rounded()
        var widths = ratios.map { ($0 * height).rounded() }
        // Rounding must not leave the last picture short of the edge.
        if let width, !widths.isEmpty { widths[widths.count - 1] += width - spacing * CGFloat(widths.count - 1) - widths.reduce(0, +) }
        return Row(items: ratios.startIndex..<ratios.endIndex, widths: widths, height: height)
    }
}
