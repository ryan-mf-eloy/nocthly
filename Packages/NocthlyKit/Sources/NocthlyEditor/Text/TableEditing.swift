import Foundation

nonisolated enum TableEditing {
    /// Goes to the next or the previous cell. After the last one there is a new row.
    static func moveToCell(in document: MarkdownDocument, caret: Int, backwards: Bool) -> TextEdit? {
        let index = document.lineIndex(at: caret)
        guard document.table(around: index) != nil else { return nil }
        let cells = TableRow.cells(in: document.units, document.lines[index].content)
        let current = cells.firstIndex { caret <= $0.upperBound } ?? cells.count - 1
        let next = backwards ? current - 1 : current + 1
        if document.lines[index].kind != .tableDelimiter, cells.indices.contains(next) {
            return select(cells[next], in: document)
        }
        var target = backwards ? index - 1 : index + 1
        if document.lines.indices.contains(target), document.lines[target].kind == .tableDelimiter { target += backwards ? -1 : 1 }
        if document.lines.indices.contains(target), document.lines[target].isTable, backwards || document.lines[target].kind != .tableHeader {
            let cells = TableRow.cells(in: document.units, document.lines[target].content)
            return (backwards ? cells.last : cells.first).map { select($0, in: document) }
        }
        guard !backwards else { return nil }
        var session = EditSession(document, selection: caret..<caret)
        return insertRow(&session, after: target - 1) ? session.finish() : nil
    }

    /// Return: a new row below, or out of the table from an empty one.
    static func addRow(_ session: inout EditSession, after index: Int) -> Bool {
        let document = session.document
        let line = document.lines[index]
        // Before the first pipe the line is being pushed down, not continued.
        guard session.selection.lowerBound > line.start + line.markerStart else { return false }
        let units = document.units
        let cells = TableRow.cells(in: units, line.content)
        if line.kind == .tableRow, cells.allSatisfy({ units.trimmingBlanks($0).isEmpty }) {
            session.apply([.init(line.start + line.quoteEnd..<line.textEnd, [])])
            return true
        }
        let isAboveRule = line.kind == .tableHeader
        return insertRow(&session, after: isAboveRule ? index + 1 : index)
    }

    private static func insertRow(_ session: inout EditSession, after index: Int) -> Bool {
        let document = session.document
        guard let table = document.table(around: index) else { return false }
        let line = document.lines[index]
        let columns = TableRow.cells(in: document.units, document.lines[table.lowerBound].content).count
        let row = "|" + String(repeating: "  |", count: columns)
        let prefix = ListEditing.quotePrefix(of: line, in: document.units)
        session.apply([.init(line.textEnd..<line.textEnd, document.lineBreak + prefix + Array(row))])
        let caret = line.textEnd + document.lineBreak.count + prefix.count + 2
        session.selection = caret..<caret
        return true
    }

    private static func select(_ cell: Range<Int>, in document: MarkdownDocument) -> TextEdit {
        var content = document.units.trimmingBlanks(cell)
        if content.isEmpty {
            let caret = min(cell.lowerBound + 1, cell.upperBound)
            content = caret..<caret
        }
        return TextEdit(content.lowerBound..<content.lowerBound, [], selection: content)
    }

    /// Rows separated by tabs, as spreadsheets copy them.
    static func markdown(fromTabSeparated text: String) -> String? {
        let rows = text.split(whereSeparator: \.isNewline).map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
        guard rows.count > 1, let columns = rows.first?.count, columns > 1, rows.allSatisfy({ $0.count == columns }) else { return nil }
        return markdown(rows: rows)
    }

    /// The first row is the header.
    static func markdown(rows: [[String]]) -> String {
        let columns = rows.map(\.count).max() ?? 0
        func cell(_ text: String) -> String {
            text.split(whereSeparator: \.isNewline).joined(separator: " ").replacing("|", with: "\\|").trimmingCharacters(in: .whitespaces)
        }
        func line(_ cells: [String]) -> String {
            let padded = cells + Array(repeating: "", count: columns - cells.count)
            return "| " + padded.map(cell).joined(separator: " | ") + " |"
        }
        guard columns > 0, let header = rows.first else { return "" }
        let rule = "| " + Array(repeating: "---", count: columns).joined(separator: " | ") + " |"
        return ([line(header), rule] + rows.dropFirst().map(line)).joined(separator: "\n")
    }
}
