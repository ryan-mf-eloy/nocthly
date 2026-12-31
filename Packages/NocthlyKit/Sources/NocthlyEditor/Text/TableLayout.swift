import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Extra space that lines the columns of a table up, however unevenly it was typed.
nonisolated enum TableLayout {
    struct Columns: Hashable, Sendable {
        var widths: [CGFloat]
        var alignments: [TableRow.Alignment]

        /// Tables wider than the text wrap anyway and are left as typed.
        func fits(in width: CGFloat) -> Bool { widths.reduce(0, +) <= width * 0.96 }
    }

    struct Padding: Hashable, Sendable {
        /// The character that gets the space after it.
        var position: Int
        var width: CGFloat
    }

    /// The widest cell of each column.
    /// - Parameters:
    ///   - lines: the whole table.
    ///   - gap: air between a column and the next one.
    ///   - width: of a cell as it looks at rest.
    /// - Returns: `nil` when there is no point in aligning.
    static func columns(
        of lines: ClosedRange<Int>, in document: MarkdownDocument, gap: CGFloat = 0, width: (Range<Int>) -> CGFloat
    ) -> Columns? {
        var columns = Columns(widths: [], alignments: [])
        for index in lines {
            let line = document.lines[index]
            if line.kind == .tableDelimiter {
                // It becomes a hairline, so its hyphens take no room.
                columns.alignments = TableRow.alignments(in: document.units, line.content) ?? []
                continue
            }
            for (column, cell) in TableRow.cells(in: document.units, line.content).enumerated() {
                if column == columns.widths.count { columns.widths.append(0) }
                columns.widths[column] = max(columns.widths[column], width(cell))
            }
        }
        guard !columns.widths.isEmpty else { return nil }
        for column in columns.widths.indices.dropLast() { columns.widths[column] += gap }
        return columns
    }

    /// - Parameter width: of a cell of this line as it looks now. A cell that shows its Markdown may be too wide.
    static func paddings(
        ofLine index: Int, in document: MarkdownDocument, columns: Columns, width: (Range<Int>) -> CGFloat
    ) -> [Padding] {
        let line = document.lines[index]
        let isRule = line.kind == .tableDelimiter
        var result: [Padding] = []
        for (column, cell) in TableRow.cells(in: document.units, line.content).enumerated() where column < columns.widths.count {
            let missing = columns.widths[column] - width(cell)
            guard missing > 0.5 else { continue }
            // Space goes after a character, so space on the left goes after the pipe that opens the cell.
            let opening = cell.lowerBound > line.start ? cell.lowerBound - 1 : nil
            let closing = cell.isEmpty ? opening : cell.upperBound - 1
            switch isRule || column >= columns.alignments.count ? .leading : columns.alignments[column] {
            case .leading: append(closing, missing, to: &result)
            case .trailing: append(opening ?? closing, missing, to: &result)
            case .center:
                append(opening ?? closing, missing / 2, to: &result)
                append(closing, missing / 2, to: &result)
            }
        }
        return result
    }

    /// An empty cell gets both halves on the same character.
    private static func append(_ position: Int?, _ width: CGFloat, to paddings: inout [Padding]) {
        guard let position else { return }
        if paddings.last?.position == position {
            paddings[paddings.count - 1].width += width
        } else {
            paddings.append(Padding(position: position, width: width))
        }
    }
}
