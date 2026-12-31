import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Extra space that lines the columns of a table up, however unevenly it was typed.
nonisolated enum TableLayout {
    struct Padding: Hashable, Sendable {
        /// The character that gets the space after it.
        var position: Int
        var width: CGFloat
    }

    /// - Parameters:
    ///   - lines: the whole table.
    ///   - limit: tables wider than this wrap anyway and are left as typed.
    ///   - width: of a stretch of text in the font of the table.
    /// - Returns: the paddings of each line, or nothing when there is no point in aligning.
    static func paddings(
        for lines: ClosedRange<Int>, in document: MarkdownDocument, limit: CGFloat, width: (Range<Int>) -> CGFloat
    ) -> [Int: [Padding]] {
        let units = document.units
        var alignments: [TableRow.Alignment] = []
        var rows: [(index: Int, cells: [Range<Int>], widths: [CGFloat])] = []
        for index in lines {
            let line = document.lines[index]
            if line.kind == .tableDelimiter { alignments = TableRow.alignments(in: units, line.content) ?? [] }
            let cells = TableRow.cells(in: units, line.content)
            rows.append((index, cells, cells.map(width)))
        }
        let columns = rows.map(\.cells.count).max() ?? 0
        guard columns > 0 else { return [:] }
        let widest = (0..<columns).map { column in rows.compactMap { column < $0.widths.count ? $0.widths[column] : nil }.max() ?? 0 }
        guard widest.reduce(0, +) <= limit else { return [:] }

        var result: [Int: [Padding]] = [:]
        for row in rows {
            var paddings: [Padding] = []
            for (column, cell) in row.cells.enumerated() {
                let missing = widest[column] - row.widths[column]
                guard missing > 0.5 else { continue }
                let isRule = document.lines[row.index].kind == .tableDelimiter
                let alignment = isRule || column >= alignments.count ? .leading : alignments[column]
                // Space goes after a character, so space on the left goes after the pipe that opens the cell.
                let opening = cell.lowerBound > document.lines[row.index].start ? cell.lowerBound - 1 : nil
                let closing = cell.isEmpty ? opening : cell.upperBound - 1
                switch alignment {
                case .leading: if let closing { paddings.append(Padding(position: closing, width: missing)) }
                case .trailing: if let position = opening ?? closing { paddings.append(Padding(position: position, width: missing)) }
                case .center:
                    if let position = opening ?? closing { paddings.append(Padding(position: position, width: missing / 2)) }
                    if let closing { paddings.append(Padding(position: closing, width: missing / 2)) }
                }
            }
            // An empty cell gets both halves on the same character.
            var merged: [Padding] = []
            for padding in paddings {
                if merged.last?.position == padding.position { merged[merged.count - 1].width += padding.width } else { merged.append(padding) }
            }
            if !merged.isEmpty { result[row.index] = merged }
        }
        return result
    }
}
