import Foundation

/// How a stretch of text looks. Fonts and colours are decided where it is drawn.
nonisolated struct TextStyle: OptionSet, Hashable, Sendable {
    var rawValue: UInt32

    static let bold = Self(rawValue: 1 << 0)
    static let italic = Self(rawValue: 1 << 1)
    static let strikethrough = Self(rawValue: 1 << 2)
    /// Inline code.
    static let code = Self(rawValue: 1 << 3)
    /// Characters that only exist for Markdown. Dimmed.
    static let syntax = Self(rawValue: 1 << 4)
    /// The words of a link.
    static let link = Self(rawValue: 1 << 5)
    /// The address of a link.
    static let address = Self(rawValue: 1 << 6)
    /// A marker that is drawn as a bullet, a checkbox or a bar in the same place.
    static let hidden = Self(rawValue: 1 << 7)
    /// The number of a list item.
    static let number = Self(rawValue: 1 << 8)
    /// The text of a task that is done.
    static let done = Self(rawValue: 1 << 9)

    static let codeKeyword = Self(rawValue: 1 << 16)
    static let codeString = Self(rawValue: 1 << 17)
    static let codeComment = Self(rawValue: 1 << 18)
    static let codeNumber = Self(rawValue: 1 << 19)
    static let codeType = Self(rawValue: 1 << 20)
}

nonisolated struct StyleRun: Hashable, Sendable {
    var range: Range<Int>
    var style: TextStyle
}

/// Collects styles over ranges that may overlap, and gives back runs that do not.
nonisolated struct StylePainter {
    private struct Mark {
        var position: Int
        var style: TextStyle
        var delta: Int
    }

    private var marks: [Mark] = []

    mutating func paint(_ range: Range<Int>, _ style: TextStyle) {
        guard !range.isEmpty else { return }
        marks.append(Mark(position: range.lowerBound, style: style, delta: 1))
        marks.append(Mark(position: range.upperBound, style: style, delta: -1))
    }

    /// Runs in order, without the parts that have no style.
    func runs() -> [StyleRun] {
        guard !marks.isEmpty else { return [] }
        let sorted = marks.sorted { $0.position < $1.position }
        var counts = [Int](repeating: 0, count: UInt32.bitWidth)
        var current = TextStyle()
        var result: [StyleRun] = []
        var start = sorted[0].position
        for mark in sorted {
            let before = current
            var bits = mark.style.rawValue
            while bits != 0 {
                let bit = bits.trailingZeroBitCount
                bits &= bits - 1
                counts[bit] += mark.delta
                let flag = TextStyle(rawValue: 1 << UInt32(bit))
                if counts[bit] > 0 { current.insert(flag) } else { current.remove(flag) }
            }
            if mark.position > start {
                Self.append(StyleRun(range: start..<mark.position, style: before), to: &result)
                start = mark.position
            }
        }
        return result
    }

    private static func append(_ run: StyleRun, to runs: inout [StyleRun]) {
        guard !run.style.isEmpty else { return }
        if let last = runs.last, last.style == run.style, last.range.upperBound == run.range.lowerBound {
            runs[runs.count - 1].range = last.range.lowerBound..<run.range.upperBound
        } else {
            runs.append(run)
        }
    }
}
