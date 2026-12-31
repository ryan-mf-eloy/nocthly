import Foundation

/// Something in a block of code that goes on in the next line.
nonisolated enum CodeCarry: Hashable, Sendable {
    case none
    case comment
    /// Index in the language's list of long strings.
    case string(Int)
}

/// A language that code blocks are coloured in. It knows words, strings, comments and numbers, not grammars.
nonisolated struct CodeLanguage: Hashable, Sendable {
    private let index: Int

    static func named(_ name: String) -> CodeLanguage? {
        indexByName[name.lowercased()].map(CodeLanguage.init(index:))
    }

    private var syntax: Syntax { Self.syntaxes[index] }

    /// What stays open after a line of code.
    func carry(after units: [UInt16], _ range: Range<Int>, from carry: CodeCarry) -> CodeCarry {
        let syntax = syntax
        guard syntax.blockComment != nil || !syntax.longStrings.isEmpty else { return .none }
        return scan(units, range, from: carry, paint: nil)
    }

    func paint(_ units: [UInt16], _ range: Range<Int>, from carry: CodeCarry, with painter: inout StylePainter) {
        // A line this long is data, not code.
        guard range.count <= 4_000 else { return }
        var pieces: [StyleRun] = []
        _ = scan(units, range, from: carry) { pieces.append(StyleRun(range: $0, style: $1)) }
        for piece in pieces { painter.paint(piece.range, piece.style) }
    }

    private func scan(
        _ units: [UInt16], _ range: Range<Int>, from carry: CodeCarry, paint: ((Range<Int>, TextStyle) -> Void)?
    ) -> CodeCarry {
        let syntax = syntax
        let limit = range.upperBound
        var index = range.lowerBound

        switch carry {
        case .none: break
        case .comment:
            guard let close = syntax.blockComment?.close,
                  let end = Self.end(of: close, in: units, from: index, limit: limit, skipsEscapes: false) else {
                paint?(range, .codeComment)
                return .comment
            }
            paint?(index..<end, .codeComment)
            index = end
        case .string(let kind):
            guard let end = Self.end(of: syntax.longStrings[kind], in: units, from: index, limit: limit, skipsEscapes: true) else {
                paint?(range, .codeString)
                return carry
            }
            paint?(index..<end, .codeString)
            index = end
        }

        while index < limit {
            let unit = units[index]
            if unit.isBlank { index += 1; continue }
            if syntax.lineComments.contains(where: { units.starts(with: $0, at: index, limit: limit) }),
               unit != Unit.hash || index == range.lowerBound || units[index - 1].isBlank {
                paint?(index..<limit, .codeComment)
                return .none
            }
            if let comment = syntax.blockComment, units.starts(with: comment.open, at: index, limit: limit) {
                let end = Self.end(of: comment.close, in: units, from: index + comment.open.count, limit: limit, skipsEscapes: false)
                paint?(index..<(end ?? limit), .codeComment)
                guard let end else { return .comment }
                index = end
                continue
            }
            if let kind = syntax.longStrings.firstIndex(where: { units.starts(with: $0, at: index, limit: limit) }) {
                let quote = syntax.longStrings[kind]
                let end = Self.end(of: quote, in: units, from: index + quote.count, limit: limit, skipsEscapes: true)
                paint?(index..<(end ?? limit), .codeString)
                guard let end else { return .string(kind) }
                index = end
                continue
            }
            if syntax.quotes.contains(unit) {
                let end = Self.end(of: [unit], in: units, from: index + 1, limit: limit, skipsEscapes: true) ?? limit
                paint?(index..<end, .codeString)
                index = end
                continue
            }
            if unit.isDigit {
                var end = index + 1
                while end < limit, units[end].isWord || units[end] == Unit.period || units[end] == Unit.underscore { end += 1 }
                paint?(index..<end, .codeNumber)
                index = end
                continue
            }
            if unit.isWord || unit == Unit.underscore || unit == 0x40 || unit == 0x24 {
                var end = index + 1
                while end < limit, units[end].isWord || units[end] == Unit.underscore { end += 1 }
                if let paint, let style = syntax.style(of: units.string(index..<end)) { paint(index..<end, style) }
                index = end
                continue
            }
            index += 1
        }
        return .none
    }

    private static func end(
        of mark: [UInt16], in units: [UInt16], from start: Int, limit: Int, skipsEscapes: Bool
    ) -> Int? {
        var index = start
        while index + mark.count <= limit {
            if skipsEscapes, units[index] == Unit.backslash { index += 2; continue }
            if units.starts(with: mark, at: index, limit: limit) { return index + mark.count }
            index += 1
        }
        return nil
    }
}

nonisolated extension CodeLanguage {
    private struct Syntax: Sendable {
        var names: [String]
        var keywords: Set<String>
        var lineComments: [[UInt16]]
        var blockComment: (open: [UInt16], close: [UInt16])?
        var quotes: [UInt16]
        /// Strings that may cross lines, tried before `quotes`.
        var longStrings: [[UInt16]]
        var ignoresCase: Bool
        var marksTypes: Bool

        init(
            _ names: String, _ keywords: String, comment: [String] = ["//"], block: (String, String)? = ("/*", "*/"),
            quotes: String = "\"'", long: [String] = [], ignoresCase: Bool = false, marksTypes: Bool = true
        ) {
            self.names = names.split(separator: " ").map(String.init)
            self.keywords = Set(keywords.split(separator: " ").map(String.init))
            lineComments = comment.map { Array($0) }
            blockComment = block.map { (Array($0.0), Array($0.1)) }
            self.quotes = Array(quotes)
            longStrings = long.map { Array($0) }
            self.ignoresCase = ignoresCase
            self.marksTypes = marksTypes
        }

        func style(of word: String) -> TextStyle? {
            if word.hasPrefix("@") || keywords.contains(ignoresCase ? word.lowercased() : word) { return .codeKeyword }
            return marksTypes && word.first?.isUppercase == true ? .codeType : nil
        }
    }

    private static let indexByName: [String: Int] = {
        var result: [String: Int] = [:]
        for (index, syntax) in syntaxes.enumerated() {
            for name in syntax.names { result[name] = index }
        }
        return result
    }()

    private static let syntaxes: [Syntax] = [
        Syntax(
            "swift",
            "actor any as async await break case catch class continue default defer deinit do else enum extension false fileprivate final for func get guard if import in init inout internal is isolated lazy let mutating nil nonisolated open override private protocol public repeat return self Self set some static struct subscript super switch throw throws true try typealias var weak where while",
            quotes: "\"", long: ["\"\"\""]
        ),
        Syntax(
            "js javascript jsx ts typescript tsx mjs",
            "abstract as async await boolean break case catch class const continue default delete do else enum export extends false finally for from function if implements import in instanceof interface let new null number of private protected public readonly return static string super switch this throw true try type typeof undefined var void while yield",
            long: ["`"]
        ),
        Syntax(
            "python py",
            "and as assert async await break class continue def del elif else except False finally for from global if import in is lambda match None nonlocal not or pass raise return self True try while with yield",
            comment: ["#"], block: nil, long: ["\"\"\"", "'''"]
        ),
        Syntax(
            "sh bash zsh shell console",
            "case cd do done echo elif else esac exit export fi for function if in local return set source sudo then until while",
            comment: ["#"], block: nil, marksTypes: false
        ),
        Syntax("json jsonc", "true false null", quotes: "\"", marksTypes: false),
        Syntax("yaml yml toml ini", "true false null yes no", comment: ["#"], block: nil, marksTypes: false),
        Syntax(
            "sql",
            "add all alter and as asc between by case check create cross default delete desc distinct drop else end exists foreign from full group having in index inner insert into is join key left like limit not null offset on or order outer primary references right select set table then union unique update values view when where with",
            comment: ["--"], ignoresCase: true, marksTypes: false
        ),
        Syntax(
            "go golang",
            "any bool break byte case chan const continue default defer else error false for func go goto if import int interface map nil package range return select string struct switch true type var",
            long: ["`"]
        ),
        Syntax(
            "rust rs",
            "as async await bool break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static str struct super trait true type unsafe use usize where while",
            quotes: "\""
        ),
        Syntax(
            "ruby rb",
            "alias and begin break case class def do else elsif end ensure false for if in module next nil not or raise require rescue return self super then true unless until when while yield",
            comment: ["#"], block: nil
        ),
        Syntax(
            "java kotlin kt c h cpp c++ objc m cs csharp c# scala dart php",
            "abstract async await bool boolean break byte case catch char class const continue data default delete do double else enum extends extern false final finally float for foreach fun function if implements import in include int interface internal is let long namespace new null nullptr object operator override package private protected public return sealed short signed sizeof static string struct super switch template this throw throws true try typedef typename union unsigned using val var virtual void volatile when where while"
        ),
        Syntax("css scss less", "important auto none inherit initial flex grid block inline absolute relative fixed sticky", marksTypes: false),
        Syntax("html xml svg", "", comment: [], block: ("<!--", "-->"), marksTypes: false),
    ]
}
