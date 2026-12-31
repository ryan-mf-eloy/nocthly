import AppKit

/// What is drawn around the text of one line. Distances count from the left edge of the text.
nonisolated struct Decoration {
    enum Card { case top, middle, bottom }
    /// A hairline under a row of a table.
    enum Rule { case head, row }

    struct Box {
        var x: CGFloat
        var isDone: Bool
    }

    struct Bullet {
        var x: CGFloat
        /// Outer items are full dots and nested ones are rings.
        var isNested: Bool
    }

    struct Picture {
        /// `nil` draws a quiet placeholder.
        var image: CGImage?
        var size: CGSize
        var x: CGFloat
    }

    var quoteBars: [CGFloat] = []
    /// How far the bars go down. TextKit puts the space between lines above the text of each of them, so a bar as tall
    /// as the line would start well before its words.
    var quoteDrop: CGFloat = 0
    var bullet: Bullet?
    var box: Box?
    var isDivider = false
    var rule: Rule?
    /// Behind the lines of a code block, which join into one.
    var card: Card?
    var cardX: CGFloat = 0
    var picture: Picture?
    // Positions count from the start of the line.
    var pills: [Range<Int>] = []
    /// How far a pill goes past its characters.
    var pillPadding: CGFloat = 1
    var matches: [Range<Int>] = []
    var currentMatch: Range<Int>?
    /// Of the font of the line, to centre shapes on the letters.
    var capHeight: CGFloat = 0
    /// Of the same font, from the baseline down.
    var descent: CGFloat = 0

    var isEmpty: Bool {
        quoteBars.isEmpty && bullet == nil && box == nil && !isDivider && rule == nil && card == nil && picture == nil && pills.isEmpty
            && matches.isEmpty && currentMatch == nil
    }
}

/// Carries a decoration on the text of its line, from the paragraph to the fragment that draws it.
nonisolated final class DecorationBox: NSObject {
    let decoration: Decoration
    init(_ decoration: Decoration) { self.decoration = decoration }
}

nonisolated extension NSAttributedString.Key {
    static let editorDecoration = NSAttributedString.Key("com.nocthly.editor.decoration")
}
