import Foundation

/// The text of a note split into lines, each with its place in the Markdown structure.
///
/// An edit only reads again the lines it touched, plus those whose context changed, such as the lines after a
/// code fence that has just been opened.
nonisolated struct MarkdownDocument: Hashable, Sendable {
    private(set) var units: [UInt16]
    /// Never empty. Text that ends in a line break has an empty last line.
    private(set) var lines: [MarkdownLine]

    init(_ text: String = "") { self.init(units: Array(text)) }

    init(units: [UInt16]) {
        self.units = units
        lines = Self.split(units, 0..<units.count, isEnd: true)
        _ = scan(from: 0, through: lines.count - 1)
    }

    var count: Int { units.count }
    var text: String { units.string }

    /// Where writing starts when the text opens: at the top, or below a title that has nothing under it yet.
    var startingCaret: Int {
        guard lines.count > 1, lines[0].headingLevel != nil, lines.dropFirst().allSatisfy({ $0.textLength == 0 }) else { return 0 }
        return count
    }

    /// Replaces a range of UTF-16 units.
    /// - Returns: the lines that may look different now.
    @discardableResult
    mutating func replace(_ range: Range<Int>, with new: [UInt16]) -> Range<Int> {
        // One unit back, because a line feed typed after a carriage return joins it.
        let first = lineIndex(at: max(range.lowerBound - 1, 0))
        let last = lineIndex(at: range.upperBound)
        let delta = new.count - range.count
        let region = lines[first].start..<lines[last].end + delta

        units.replaceSubrange(range, with: new)
        let fresh = Self.split(units, region, isEnd: last == lines.count - 1)
        if delta != 0 {
            for index in lines.index(after: last)..<lines.endIndex { lines[index].start += delta }
        }
        // The stored context of what follows must stay, to know where reading again can stop.
        lines.replaceSubrange(first...last, with: fresh)
        return scan(from: first, through: first + fresh.count - 1)
    }

    /// The line that holds a position. A position after a line break belongs to the next line.
    func lineIndex(at position: Int) -> Int {
        var low = 0
        var high = lines.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if lines[middle].start <= position { low = middle } else { high = middle - 1 }
        }
        return low
    }

    func line(at position: Int) -> MarkdownLine { lines[lineIndex(at: position)] }

    /// The lines a selection touches. One that ends right after a line break does not touch the next line.
    func lineIndices(in selection: Range<Int>) -> ClosedRange<Int> {
        let first = lineIndex(at: selection.lowerBound)
        var last = lineIndex(at: selection.upperBound)
        if last > first, lines[last].start == selection.upperBound { last -= 1 }
        return first...last
    }

    /// The whole block of code around a line, fences included.
    func codeBlock(around index: Int) -> ClosedRange<Int>? {
        guard lines[index].isCode else { return nil }
        var first = index
        while first > 0, lines[first].kind != .fenceOpen { first -= 1 }
        var last = index
        while last + 1 < lines.count, lines[last].kind != .fenceClose, lines[last + 1].isCode, lines[last + 1].kind != .fenceOpen {
            last += 1
        }
        return first...last
    }

    func table(around index: Int) -> ClosedRange<Int>? {
        guard lines[index].isTable else { return nil }
        var first = index
        while first > 0, lines[first].kind != .tableHeader { first -= 1 }
        var last = index
        while last + 1 < lines.count, lines[last + 1].isTable, lines[last + 1].kind != .tableHeader { last += 1 }
        return first...last
    }

    // MARK: - Reading

    /// - Parameter isEnd: the region goes to the end of the text, where there is always a line without a break.
    private static func split(_ units: [UInt16], _ region: Range<Int>, isEnd: Bool) -> [MarkdownLine] {
        var result: [MarkdownLine] = []
        var start = region.lowerBound
        var index = start
        while index < region.upperBound {
            let unit = units[index]
            guard unit.isLineBreak else { index += 1; continue }
            let isPair = unit == Unit.carriageReturn && index + 1 < units.count && units[index + 1] == Unit.newline
            result.append(MarkdownLine(start: start, textLength: index - start, breakLength: isPair ? 2 : 1))
            index += isPair ? 2 : 1
            start = index
        }
        if isEnd {
            result.append(MarkdownLine(start: start, textLength: region.upperBound - start))
        }
        return result
    }

    /// Reads `first...last` and goes on while the context of the next line differs from the one it was read with.
    private mutating func scan(from first: Int, through last: Int) -> Range<Int> {
        var lower = first
        // A line is the head of a table because of the line below it.
        if first > 0 {
            let before = lines[first - 1]
            scanLine(first - 1)
            if lines[first - 1] != before { lower = first - 1 }
        }
        var index = first
        while index < lines.count {
            let entry = index == 0 ? BlockState.text : lines[index - 1].exit
            if index > last, lines[index].entry == entry { break }
            scanLine(index)
            index += 1
        }
        return lower..<index
    }

    private mutating func scanLine(_ index: Int) {
        let entry = index == 0 ? BlockState.text : lines[index - 1].exit
        let next = index + 1 < lines.count ? lines[index + 1].start..<lines[index + 1].textEnd : nil
        LineScanner.scan(&lines[index], in: units, next: next, entry: entry)
    }
}
