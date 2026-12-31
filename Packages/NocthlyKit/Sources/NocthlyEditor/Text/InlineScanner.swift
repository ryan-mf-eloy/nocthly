import Foundation

/// The formatting inside one line. Positions count from the start of the document.
nonisolated struct InlineLayout: Hashable, Sendable {
    struct Span: Hashable, Sendable {
        var format: InlineFormat
        /// With the markers.
        var outer: Range<Int>
        var content: Range<Int>
    }

    struct Link: Hashable, Sendable {
        enum Target: Hashable, Sendable {
            case web(Range<Int>)
            /// `[[…]]`
            case note(Range<Int>)
            case image(Range<Int>)
        }

        var outer: Range<Int>
        /// The words shown. Equal to the target for a bare address.
        var label: Range<Int>
        var target: Target
        /// Written as `<…>` or with nothing around it.
        var isBare = false

        /// Without words of its own, a link shows where it goes. `nil` when it has neither.
        var shown: Range<Int>? {
            guard label.isEmpty else { return label }
            return switch target {
            case .web(let address): address.isEmpty ? nil : address
            case .image(let address): address.isEmpty ? nil : label
            case .note: label
            }
        }
    }

    var spans: [Span] = []
    var links: [Link] = []
    /// `\` before a character that would otherwise be Markdown.
    var escapes: [Int] = []

    func paint(with painter: inout StylePainter) {
        for span in spans {
            painter.paint(span.content, span.format.style)
            painter.paint(span.outer.lowerBound..<span.content.lowerBound, .syntax)
            painter.paint(span.content.upperBound..<span.outer.upperBound, .syntax)
        }
        for link in links { Self.paint(link, with: &painter) }
        for escape in escapes { painter.paint(escape..<escape + 1, .syntax) }
    }

    private static func paint(_ link: Link, with painter: inout StylePainter) {
        guard let shown = link.shown else { return painter.paint(link.outer, .link) }
        painter.paint(shown, .link)
        painter.paint(link.outer.lowerBound..<shown.lowerBound, .syntax)
        let rest = shown.upperBound..<link.outer.upperBound
        switch link.target {
        case .web(let address) where !link.isBare && address != shown, .image(let address):
            painter.paint(rest.lowerBound..<address.lowerBound, .syntax)
            painter.paint(address, [.syntax, .address])
            painter.paint(address.upperBound..<rest.upperBound, .syntax)
        default:
            painter.paint(rest, .syntax)
        }
    }
}

nonisolated enum InlineFormat: CaseIterable, Hashable, Sendable {
    case bold, italic, strikethrough, code

    var marker: [UInt16] {
        switch self {
        case .bold: [Unit.asterisk, Unit.asterisk]
        case .italic: [Unit.asterisk]
        case .strikethrough: [Unit.tilde, Unit.tilde]
        case .code: [Unit.backtick]
        }
    }

    var style: TextStyle {
        switch self {
        case .bold: .bold
        case .italic: .italic
        case .strikethrough: .strikethrough
        case .code: .code
        }
    }
}

/// Finds emphasis, code, links and note links in one line, following CommonMark's rules for what opens and closes.
/// The time it takes grows with the length of the line, not with its square.
nonisolated struct InlineScanner {
    private struct Delimiter {
        var unit: UInt16
        var start: Int
        var length: Int
        let originalLength: Int
        var canOpen: Bool
        var canClose: Bool
        var previous: Int?
        var next: Int?
    }

    private struct Bracket {
        var position: Int
        var isImage: Bool
        /// Delimiters after this one are inside the brackets.
        var lastDelimiter: Int?
        var firstLink: Int
    }

    /// Longer addresses are left alone, so that a line of nothing but brackets stays cheap.
    private static let maximumAddress = 2_048

    private let units: [UInt16]
    private let range: Range<Int>
    private var layout = InlineLayout()
    private var delimiters: [Delimiter] = []
    private var firstDelimiter: Int?
    private var lastDelimiter: Int?
    private var brackets: [Bracket] = []
    /// Where the runs of backticks of each length start.
    private var backticks: [Int: [Int]]?

    static func scan(_ units: [UInt16], _ range: Range<Int>) -> InlineLayout {
        var scanner = InlineScanner(units: units, range: range)
        scanner.run()
        return scanner.layout
    }

    private init(units: [UInt16], range: Range<Int>) {
        self.units = units
        self.range = range
    }

    private mutating func run() {
        var index = range.lowerBound
        while index < range.upperBound {
            switch units[index] {
            case Unit.backslash:
                if index + 1 < range.upperBound, units[index + 1].isASCIIPunctuation {
                    layout.escapes.append(index)
                    index += 2
                } else {
                    index += 1
                }
            case Unit.backtick: index = code(at: index)
            case Unit.asterisk, Unit.underscore, Unit.tilde: index = delimiterRun(at: index)
            case Unit.exclamation where at(index + 1) == Unit.openBracket: index = openBracket(at: index, isImage: true)
            case Unit.openBracket: index = noteLink(at: index) ?? openBracket(at: index, isImage: false)
            case Unit.closeBracket: index = closeBracket(at: index)
            case Unit.lessThan: index = angleLink(at: index) ?? index + 1
            case 0x68, 0x48: index = bareLink(at: index) ?? index + 1 // h, H
            default: index += 1
            }
        }
        closeEmphasis(after: nil)
        layout.spans.sort { $0.outer.lowerBound < $1.outer.lowerBound }
        layout.links.sort { $0.outer.lowerBound < $1.outer.lowerBound }
    }

    private func at(_ index: Int) -> UInt16? { range.contains(index) ? units[index] : nil }

    // MARK: - Code

    private mutating func code(at index: Int) -> Int {
        let length = units.runLength(of: Unit.backtick, at: index, limit: range.upperBound)
        let after = index + length
        guard let close = nextBackticks(length, after: after) else { return after }
        layout.spans.append(.init(format: .code, outer: index..<close + length, content: after..<close))
        return close + length
    }

    private mutating func nextBackticks(_ length: Int, after position: Int) -> Int? {
        if backticks == nil {
            var runs: [Int: [Int]] = [:]
            var index = position
            while index < range.upperBound {
                let run = units.runLength(of: Unit.backtick, at: index, limit: range.upperBound)
                if run > 0 { runs[run, default: []].append(index) }
                index += max(run, 1)
            }
            // Last first, so that the ones already passed can be dropped from the end.
            backticks = runs.mapValues { $0.reversed() }
        }
        while let candidate = backticks?[length]?.last {
            if candidate >= position { return candidate }
            backticks?[length]?.removeLast()
        }
        return nil
    }

    // MARK: - Links

    private mutating func openBracket(at index: Int, isImage: Bool) -> Int {
        brackets.append(Bracket(position: index, isImage: isImage, lastDelimiter: lastDelimiter, firstLink: layout.links.count))
        return index + (isImage ? 2 : 1)
    }

    private mutating func noteLink(at index: Int) -> Int? {
        guard at(index + 1) == Unit.openBracket else { return nil }
        var end = index + 2
        while end < range.upperBound, units[end] != Unit.openBracket, units[end] != Unit.closeBracket { end += 1 }
        let title = index + 2..<end
        guard at(end) == Unit.closeBracket, at(end + 1) == Unit.closeBracket, !units.trimmingBlanks(title).isEmpty else { return nil }
        layout.links.append(.init(outer: index..<end + 2, label: title, target: .note(title)))
        return end + 2
    }

    private mutating func closeBracket(at index: Int) -> Int {
        guard let bracket = brackets.popLast() else { return index + 1 }
        guard at(index + 1) == Unit.openParenthesis, let destination = destination(from: index + 2) else { return index + 1 }
        closeEmphasis(after: bracket.lastDelimiter)
        let label = bracket.position + (bracket.isImage ? 2 : 1)..<index
        // An address used as the words of a link is not a link of its own.
        let inner = layout.links[bracket.firstLink...].filter { !$0.isBare }
        layout.links.replaceSubrange(bracket.firstLink..., with: inner)
        layout.links.append(.init(
            outer: bracket.position..<destination.end, label: label,
            target: bracket.isImage ? .image(destination.address) : .web(destination.address)
        ))
        // A link cannot hold another one.
        if !bracket.isImage { brackets.removeAll { !$0.isImage } }
        return destination.end
    }

    /// Reads `address "title")`.
    private func destination(from start: Int) -> (address: Range<Int>, end: Int)? {
        let limit = min(range.upperBound, start + Self.maximumAddress)
        var index = units.skippingBlanks(from: start, limit: limit)
        guard index < limit else { return nil }
        let address: Range<Int>
        if units[index] == Unit.lessThan {
            let first = index + 1
            index = first
            while index < limit, units[index] != Unit.greaterThan { index += 1 }
            guard index < limit else { return nil }
            address = first..<index
            index += 1
        } else {
            let first = index
            var depth = 0
            while index < limit, !units[index].isWhitespace {
                if units[index] == Unit.backslash { index += 2; continue }
                if units[index] == Unit.openParenthesis { depth += 1 }
                if units[index] == Unit.closeParenthesis {
                    if depth == 0 { break }
                    depth -= 1
                }
                index += 1
            }
            index = min(index, limit)
            address = first..<index
        }
        index = units.skippingBlanks(from: index, limit: limit)
        if index < limit, index > address.upperBound, units[index] == Unit.doubleQuote || units[index] == Unit.singleQuote {
            let quote = units[index]
            index += 1
            while index < limit, units[index] != quote { index += units[index] == Unit.backslash ? 2 : 1 }
            index = units.skippingBlanks(from: index + 1, limit: limit)
        }
        guard index < limit, units[index] == Unit.closeParenthesis else { return nil }
        return (address, index + 1)
    }

    private static let schemes: [[UInt16]] = ["https://", "http://", "mailto:"].map { Array($0) }

    private func startsWithScheme(at index: Int) -> Int? {
        for scheme in Self.schemes where index + scheme.count < range.upperBound {
            if scheme.indices.allSatisfy({ units[index + $0] | (units[index + $0].isASCIILetter ? 0x20 : 0) == scheme[$0] }) {
                return scheme.count
            }
        }
        return nil
    }

    private mutating func angleLink(at index: Int) -> Int? {
        guard startsWithScheme(at: index + 1) != nil else { return nil }
        let limit = min(range.upperBound, index + Self.maximumAddress)
        var end = index + 1
        while end < limit, units[end] != Unit.greaterThan {
            if units[end].isWhitespace || units[end] == Unit.lessThan { return nil }
            end += 1
        }
        guard end < limit else { return nil }
        let address = index + 1..<end
        layout.links.append(.init(outer: index..<end + 1, label: address, target: .web(address), isBare: true))
        return end + 1
    }

    private mutating func bareLink(at index: Int) -> Int? {
        if index > range.lowerBound, units[index - 1].isWord { return nil }
        guard let scheme = startsWithScheme(at: index) else { return nil }
        let limit = min(range.upperBound, index + Self.maximumAddress)
        var end = index + scheme
        while end < limit, !units[end].isWhitespace, units[end] != Unit.lessThan {
            // Inside brackets the address may be the words of a link, which end at the bracket.
            if units[end] == Unit.closeBracket, !brackets.isEmpty { break }
            end += 1
        }
        end = trimmingAddress(index..<end)
        guard end > index + scheme else { return nil }
        layout.links.append(.init(outer: index..<end, label: index..<end, target: .web(index..<end), isBare: true))
        return end
    }

    /// Punctuation at the end belongs to the sentence, and so does a parenthesis that was opened before the address.
    private func trimmingAddress(_ range: Range<Int>) -> Int {
        var end = range.upperBound
        var depth = 0
        for unit in units[range] {
            if unit == Unit.openParenthesis { depth += 1 }
            if unit == Unit.closeParenthesis { depth -= 1 }
        }
        let trailing = Array(".,:;!?*_~'\"")
        while end > range.lowerBound {
            let last = units[end - 1]
            if last == Unit.closeParenthesis, depth < 0 { depth += 1 } else if !trailing.contains(last) { break }
            end -= 1
        }
        return end
    }

    // MARK: - Emphasis

    private mutating func delimiterRun(at index: Int) -> Int {
        let unit = units[index]
        let length = units.runLength(of: unit, at: index, limit: range.upperBound)
        let end = index + length
        if unit == Unit.tilde, length != 2 { return end }

        let before = at(index - 1)
        let after = at(end)
        let spaceBefore = before?.isWhitespace ?? true
        let spaceAfter = after?.isWhitespace ?? true
        let punctuationBefore = before?.isPunctuation ?? false
        let punctuationAfter = after?.isPunctuation ?? false
        let leftFlanking = !spaceAfter && (!punctuationAfter || spaceBefore || punctuationBefore)
        let rightFlanking = !spaceBefore && (!punctuationBefore || spaceAfter || punctuationAfter)
        let isUnderscore = unit == Unit.underscore

        delimiters.append(Delimiter(
            unit: unit, start: index, length: length, originalLength: length,
            canOpen: leftFlanking && (!isUnderscore || !rightFlanking || punctuationBefore),
            canClose: rightFlanking && (!isUnderscore || !leftFlanking || punctuationAfter),
            previous: lastDelimiter
        ))
        if let lastDelimiter { delimiters[lastDelimiter].next = delimiters.count - 1 } else { firstDelimiter = delimiters.count - 1 }
        lastDelimiter = delimiters.count - 1
        return end
    }

    private struct OpenerKey: Hashable {
        var unit: UInt16
        var remainder: Int
        var canOpen: Bool
    }

    /// Pairs the delimiters after `bottom` and forgets them.
    private mutating func closeEmphasis(after bottom: Int?) {
        // Below these there is nothing left that could open that kind of closer.
        var searched: [OpenerKey: Int] = [:]
        var closer = bottom.map { delimiters[$0].next } ?? firstDelimiter
        while let current = closer {
            guard delimiters[current].canClose else {
                closer = delimiters[current].next
                continue
            }
            let key = OpenerKey(
                unit: delimiters[current].unit, remainder: delimiters[current].originalLength % 3, canOpen: delimiters[current].canOpen
            )
            let floor = searched[key] ?? -1
            var opener = delimiters[current].previous
            while let candidate = opener, candidate != bottom, candidate > floor, !pairs(candidate, current) {
                opener = delimiters[candidate].previous
            }
            if let found = opener, found != bottom, found > floor {
                match(found, current)
                if delimiters[current].length == 0 { closer = delimiters[current].next }
            } else {
                searched[key] = delimiters[current].previous ?? -1
                closer = delimiters[current].next
                if !delimiters[current].canOpen { remove(current) }
            }
        }
        lastDelimiter = bottom
        if let bottom { delimiters[bottom].next = nil } else { firstDelimiter = nil }
        delimiters.removeSubrange((bottom.map { $0 + 1 } ?? 0)...)
    }

    private func pairs(_ opener: Int, _ closer: Int) -> Bool {
        let open = delimiters[opener]
        let close = delimiters[closer]
        guard open.canOpen, open.unit == close.unit else { return false }
        guard open.canClose || close.canOpen else { return true }
        return (open.originalLength + close.originalLength) % 3 != 0
            || (open.originalLength % 3 == 0 && close.originalLength % 3 == 0)
    }

    private mutating func match(_ opener: Int, _ closer: Int) {
        let size = delimiters[opener].length >= 2 && delimiters[closer].length >= 2 ? 2 : 1
        let open = delimiters[opener].start + delimiters[opener].length - size
        let close = delimiters[closer].start
        let format: InlineFormat = delimiters[opener].unit == Unit.tilde ? .strikethrough : size == 2 ? .bold : .italic
        layout.spans.append(.init(format: format, outer: open..<close + size, content: open + size..<close))

        delimiters[opener].length -= size
        delimiters[closer].length -= size
        delimiters[closer].start += size
        // What was between them can no longer pair with anything outside.
        delimiters[opener].next = closer
        delimiters[closer].previous = opener
        if delimiters[opener].length == 0 { remove(opener) }
        if delimiters[closer].length == 0 {
            let next = delimiters[closer].next
            remove(closer)
            delimiters[closer].next = next
        }
    }

    private mutating func remove(_ index: Int) {
        let previous = delimiters[index].previous
        let next = delimiters[index].next
        if let previous { delimiters[previous].next = next } else { firstDelimiter = next }
        if let next { delimiters[next].previous = previous }
    }
}
