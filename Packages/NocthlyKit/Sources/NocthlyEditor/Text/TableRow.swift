import Foundation

/// Reads the cells of one line of a table.
nonisolated enum TableRow {
    enum Alignment: Hashable, Sendable { case leading, center, trailing }

    static func hasPipe(in units: [UInt16], _ range: Range<Int>) -> Bool {
        var index = range.lowerBound
        while index < range.upperBound {
            if units[index] == Unit.backslash { index += 2; continue }
            if units[index] == Unit.pipe { return true }
            index += 1
        }
        return false
    }

    /// The pipes that separate cells, which leaves out `\|`.
    static func pipes(in units: [UInt16], _ range: Range<Int>) -> [Int] {
        range.filter { units[$0] == Unit.pipe && ($0 == range.lowerBound || units[$0 - 1] != Unit.backslash) }
    }

    /// Everything between two pipes, spaces included. A pipe at the edge of the line opens no cell.
    static func cells(in units: [UInt16], _ range: Range<Int>) -> [Range<Int>] {
        let line = units.trimmingBlanks(range)
        guard !line.isEmpty else { return [] }
        var cells: [Range<Int>] = []
        var start = units[line.lowerBound] == Unit.pipe ? line.lowerBound + 1 : line.lowerBound
        var index = start
        while index < line.upperBound {
            if units[index] == Unit.backslash { index += 2; continue }
            if units[index] == Unit.pipe {
                cells.append(start..<index)
                start = index + 1
            }
            index += 1
        }
        if start < line.upperBound { cells.append(start..<line.upperBound) }
        return cells
    }

    /// The columns of a `| :-- | --: |` line, or `nil` when it is not one.
    static func alignments(in units: [UInt16], _ range: Range<Int>) -> [Alignment]? {
        guard hasPipe(in: units, range) else { return nil }
        var result: [Alignment] = []
        for cell in cells(in: units, range) {
            var rule = units.trimmingBlanks(cell)
            guard !rule.isEmpty else { return nil }
            let startsWithColon = units[rule.lowerBound] == Unit.colon
            if startsWithColon { rule = rule.lowerBound + 1..<rule.upperBound }
            guard !rule.isEmpty else { return nil }
            let endsWithColon = units[rule.upperBound - 1] == Unit.colon
            if endsWithColon { rule = rule.lowerBound..<rule.upperBound - 1 }
            guard !rule.isEmpty, units[rule].allSatisfy({ $0 == Unit.hyphen }) else { return nil }
            result.append(endsWithColon ? (startsWithColon ? .center : .trailing) : .leading)
        }
        return result.isEmpty ? nil : result
    }
}
