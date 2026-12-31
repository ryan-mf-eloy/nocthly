import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the parts of a line go, in points from the left edge of the text.
///
/// The Markdown before the words keeps its characters but is stretched or squeezed to a fixed width. So the text of
/// bullets, tasks and short numbers starts at the same place, and what is drawn over the markers fits.
nonisolated struct LineMetrics: Hashable, Sendable {
    /// Characters that together take exactly this width.
    struct Stretch: Hashable, Sendable {
        var range: Range<Int>
        var width: CGFloat
    }

    var stretches: [Stretch] = []
    var quoteBars: [CGFloat] = []
    /// Where the dot or the number begins.
    var marker: CGFloat = 0
    /// Where the check box begins.
    var box: CGFloat = 0
    /// Where the text begins and its other lines hang from.
    var hang: CGFloat = 0

    static let quoteStep: CGFloat = 16
    static func column(_ fontSize: CGFloat) -> CGFloat { fontSize * 0.72 }
    /// Text that starts further right than this is left as typed: hanging from there would leave no room for it.
    private static let maximumColumns = 16

    /// - Parameter width: of a stretch of text as it is.
    static func make(for line: MarkdownLine, in units: [UInt16], fontSize: CGFloat, width: (Range<Int>) -> CGFloat) -> LineMetrics {
        var metrics = LineMetrics()
        let column = column(fontSize)
        let quoteEnd = line.start + line.quoteEnd
        if line.quoteDepth > 0 {
            metrics.quoteBars = (0..<line.quoteDepth).map { CGFloat($0) * quoteStep }
            metrics.hang = CGFloat(line.quoteDepth) * quoteStep
            metrics.stretches.append(Stretch(range: line.start..<quoteEnd, width: metrics.hang))
        }
        guard !line.isCode, !line.isTable, line.kind != .blank else { return metrics }

        let indentation = quoteEnd..<line.start + line.markerStart
        if !indentation.isEmpty {
            let columns = units[indentation].reduce(0) { $0 + ($1 == Unit.tab ? 4 : 1) }
            guard columns <= maximumColumns else { return metrics }
            let indent = CGFloat(columns) * column
            // Tabs get their width from the tab stops, which are four columns apart.
            if !units[indentation].contains(Unit.tab) { metrics.stretches.append(Stretch(range: indentation, width: indent)) }
            metrics.hang += indent
        }
        metrics.marker = metrics.hang
        metrics.box = metrics.hang
        guard let item = line.item else { return metrics }

        let marker = line.start + line.markerStart..<line.start + line.contentStart
        let isTask = item.isDone != nil
        if item.number == nil {
            metrics.stretches.append(Stretch(range: marker, width: column * 2))
            metrics.hang += column * 2
        } else {
            let box = isTask ? LineStyle.taskBox(of: line, in: units) : marker.upperBound..<marker.upperBound
            let number = marker.lowerBound..<box.lowerBound
            let numberWidth = max(column * 2, width(number).rounded(.up))
            metrics.stretches.append(Stretch(range: number, width: numberWidth))
            metrics.hang += numberWidth
            metrics.box = metrics.hang
            if isTask {
                metrics.stretches.append(Stretch(range: box, width: column * 2))
                metrics.hang += column * 2
            }
        }
        return metrics
    }
}
