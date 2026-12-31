import Foundation

/// Splits code into coloured pieces. It knows words, strings, comments and numbers, not grammars.
public nonisolated enum CodeHighlighter {
    public enum Kind: Hashable, Sendable { case plain, keyword, string, comment, number, type }

    public struct Token: Hashable, Sendable {
        public internal(set) var text: String
        public internal(set) var kind: Kind
    }

    /// Longer code stays plain, so a huge block cannot stall the interface.
    static let maximumLength = 20_000

    /// - Parameter language: the name after the fence of a Markdown block. An unknown one gives a single plain token.
    public static func tokens(in code: String, language: String?) -> [Token] {
        guard let syntax = Syntax.named(language), code.utf8.count <= maximumLength else {
            return code.isEmpty ? [] : [Token(text: code, kind: .plain)]
        }
        var scanner = Scanner(characters: Array(code), syntax: syntax)
        return scanner.run()
    }

    struct Syntax: Sendable {
        var keywords: Set<String>
        var lineComments: [String] = ["//"]
        var blockComment: (open: String, close: String)? = ("/*", "*/")
        var quotes: Set<Character> = ["\"", "'"]
        /// Strings that may cross lines, tried before `quotes`.
        var longQuotes: [String] = []
        var ignoresCase = false
        var marksTypes = true

        static func named(_ language: String?) -> Syntax? {
            switch language?.lowercased() {
            case "swift":
                Syntax(keywords: words("actor any as associatedtype async await borrowing break case catch class consuming continue default defer deinit do else enum extension fallthrough false fileprivate final for func get guard if import in indirect init inout internal is isolated lazy let mutating nil nonisolated open operator override package private protocol public repeat rethrows return self Self sending set some static struct subscript super switch throw throws true try typealias unowned var weak where while"), quotes: ["\""], longQuotes: ["\"\"\""])
            case "js", "javascript", "jsx", "ts", "typescript", "tsx", "mjs":
                Syntax(keywords: words("abstract any as async await boolean break case catch class const constructor continue debugger declare default delete do else enum export extends false finally for from function get if implements import in instanceof interface keyof let namespace new never null number object of private protected public readonly return satisfies set static string super switch this throw true try type typeof undefined unknown var void while with yield"), longQuotes: ["`"])
            case "py", "python":
                Syntax(keywords: words("and as assert async await break case class continue def del elif else except False finally for from global if import in is lambda match None nonlocal not or pass raise return self True try while with yield"), lineComments: ["#"], blockComment: nil, longQuotes: ["\"\"\"", "'''"])
            case "sh", "bash", "zsh", "shell", "console":
                Syntax(keywords: words("case do done elif else esac exit export fi for function if in local return select set source then until while cd echo sudo"), lineComments: ["#"], blockComment: nil, longQuotes: ["\"", "'"], marksTypes: false)
            case "json", "jsonc", "json5":
                Syntax(keywords: words("true false null"), quotes: ["\""], marksTypes: false)
            case "yaml", "yml", "toml", "ini":
                Syntax(keywords: words("true false null yes no on off"), lineComments: ["#"], blockComment: nil, marksTypes: false)
            case "sql":
                Syntax(keywords: words("add all alter and as asc between by case check column constraint create cross default delete desc distinct drop else end exists foreign from full group having in index inner insert into is join key left like limit not null offset on or order outer primary references right select set table then union unique update values view when where with"), lineComments: ["--"], ignoresCase: true, marksTypes: false)
            case "go", "golang":
                Syntax(keywords: words("any bool break byte case chan const continue default defer else error fallthrough false float64 for func go goto if import int int64 interface iota map nil package range return rune select string struct switch true type uint8 var"), longQuotes: ["`"])
            case "rs", "rust":
                Syntax(keywords: words("as async await bool break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static str struct super trait true type u8 u32 u64 i32 i64 unsafe use usize where while"), quotes: ["\""])
            case "rb", "ruby":
                Syntax(keywords: words("alias and begin break case class def do else elsif end ensure false for if in module next nil not or raise redo require rescue retry return self super then true unless until when while yield"), lineComments: ["#"], blockComment: nil)
            case "java", "kotlin", "kt", "c", "h", "cpp", "c++", "cc", "hpp", "objc", "objective-c", "m", "cs", "csharp", "c#", "scala", "dart", "php":
                Syntax(keywords: words("abstract async auto await bool boolean break byte case catch char class const constexpr continue data default delete do double else enum explicit extends extern false final finally float for foreach fun function goto if implements import in include inline int interface internal is let long namespace new noexcept null nullptr object operator override package private protected public return sealed short signed sizeof static string struct super suspend switch template this throw throws true try typedef typename union unsigned use using val var virtual void volatile when where while"))
            case "css", "scss", "less":
                Syntax(keywords: words("important auto none inherit initial flex grid block inline absolute relative fixed sticky"), marksTypes: false)
            case "html", "xml", "svg", "vue":
                Syntax(keywords: [], lineComments: [], blockComment: ("<!--", "-->"), marksTypes: false)
            default:
                nil
            }
        }

        private static func words(_ list: String) -> Set<String> {
            Set(list.split(separator: " ").map(String.init))
        }
    }

    private struct Scanner {
        let characters: [Character]
        let syntax: Syntax
        var position = 0
        var tokens: [Token] = []

        init(characters: [Character], syntax: Syntax) {
            self.characters = characters
            self.syntax = syntax
        }

        mutating func run() -> [Token] {
            while position < characters.count { step() }
            return tokens
        }

        private mutating func step() {
            let character = characters[position]
            if let open = syntax.lineComments.first(where: starts), isCommentStart(open) {
                take(to: end(of: "\n", from: position, includingIt: false), as: .comment)
            } else if let comment = syntax.blockComment, starts(comment.open) {
                take(to: end(of: comment.close, from: position + comment.open.count), as: .comment)
            } else if let quote = syntax.longQuotes.first(where: starts) {
                take(to: endOfString(quote, crossesLines: true), as: .string)
            } else if syntax.quotes.contains(character) {
                take(to: endOfString(String(character), crossesLines: false), as: .string)
            } else if character.isNumber {
                take(to: endOfRun { $0.isNumber || $0.isLetter || $0 == "." || $0 == "_" }, as: .number)
            } else if character.isLetter || character == "_" || character == "@" || character == "$" {
                let end = endOfRun { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "@" || $0 == "$" }
                take(to: end, as: kind(of: String(characters[position..<end])))
            } else {
                take(to: position + 1, as: .plain)
            }
        }

        /// "#" and "--" only open a comment at the start of a word: `$#` and `a--` are code.
        private func isCommentStart(_ open: String) -> Bool {
            guard open == "#", position > 0 else { return true }
            return characters[position - 1].isWhitespace
        }

        private func kind(of word: String) -> Kind {
            if syntax.keywords.contains(syntax.ignoresCase ? word.lowercased() : word) { return .keyword }
            if word.hasPrefix("@") { return .keyword }
            return syntax.marksTypes && word.first?.isUppercase == true ? .type : .plain
        }

        private func starts(_ text: String) -> Bool {
            var index = position
            for character in text {
                guard index < characters.count, characters[index] == character else { return false }
                index += 1
            }
            return true
        }

        private func end(of text: String, from start: Int, includingIt: Bool = true) -> Int {
            let target = Array(text)
            var index = start
            while index + target.count <= characters.count {
                if characters[index..<(index + target.count)].elementsEqual(target) {
                    return includingIt ? index + target.count : index
                }
                index += 1
            }
            return characters.count
        }

        private func endOfString(_ quote: String, crossesLines: Bool) -> Int {
            let target = Array(quote)
            var index = position + target.count
            while index < characters.count {
                if characters[index] == "\\" { index += 2; continue }
                if !crossesLines, characters[index].isNewline { return index }
                if index + target.count <= characters.count, characters[index..<(index + target.count)].elementsEqual(target) {
                    return index + target.count
                }
                index += 1
            }
            return characters.count
        }

        private func endOfRun(_ belongs: (Character) -> Bool) -> Int {
            var index = position + 1
            while index < characters.count, belongs(characters[index]) { index += 1 }
            return index
        }

        private mutating func take(to end: Int, as kind: Kind) {
            let end = min(max(end, position + 1), characters.count)
            let text = String(characters[position..<end])
            position = end
            if tokens.last?.kind == kind { tokens[tokens.count - 1].text += text } else { tokens.append(Token(text: text, kind: kind)) }
        }
    }
}
