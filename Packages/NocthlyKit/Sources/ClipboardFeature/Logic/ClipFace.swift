import CoreGraphics
import Foundation
import NocthlyCore
import NocthlyDesign

/// What a clip looks like in the grid: the thing itself, and how much room it wants.
nonisolated struct ClipFace: Hashable, Sendable {
    enum Look: Hashable, Sendable {
        /// - isLarge: a few words, set in larger type.
        case text(String, isLarge: Bool)
        case code(String, language: String?)
        case link(ClipLink, title: String)
        case image
        case color(NColorValue)
        case files([URL])
    }

    var look: Look
    /// The width it would have alone.
    var width: CGFloat
    /// Less than this and it cannot be read, or its buttons do not fit.
    var minimum: CGFloat
    /// How much of the room left over in a row it takes, or gives.
    var give: CGFloat
    /// There is more than the tile shows.
    var isCut: Bool

    /// - Parameter mayHavePicture: the site of a link has one, or was not asked yet.
    init(_ clip: Clip, mayHavePicture: Bool = false) {
        minimum = 100
        give = 1
        isCut = false
        let height = ClipPlan.rowHeight
        switch clip.kind {
        case .image:
            look = .image
            let ratio = CGFloat(max(clip.pixelWidth ?? 4, 1)) / CGFloat(max(clip.pixelHeight ?? 3, 1))
            width = height * min(max(ratio, 1.05), 2.3)
            // A picture is cut to fit, so it bends the least.
            give = 0.25
            isCut = true
        case .color:
            look = NColorValue(hex: clip.text).map(Look.color) ?? .text(clip.text, isLarge: true)
            width = 104
            give = 0.6
        case .files:
            let files = clip.fileURLs
            look = .files(files)
            width = files.count > 1 ? 128 : 116
            give = 0.4
            isCut = files.count > 1
        case .link:
            let link = ClipLink(clip.text)
            let title = clip.title?.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) ?? ""
            look = .link(link, title: title.isEmpty ? (link.path.isEmpty ? link.host : link.path) : title)
            // With room for the picture of its site, which may come later: a tile does not grow when it does.
            width = mayHavePicture ? 264 : 206
            minimum = mayHavePicture ? 196 : 150
            isCut = true
        case .text:
            if let code = CodeGuess(clip.text, from: clip.source?.bundleID) {
                let sample = Self.sample(of: clip.text, isCode: true)
                look = .code(sample.text, language: code.language)
                width = min(max(40 + 3.4 * CGFloat(sample.text.count), 170), 250)
                minimum = 150
                isCut = sample.isCut || sample.text.count > 90 || sample.text.count(where: \.isNewline) > 2
            } else {
                let sample = Self.sample(of: clip.text, isCode: false)
                let isLarge = sample.text.count <= 24 && !sample.text.contains("\n")
                look = .text(sample.text, isLarge: isLarge)
                width = isLarge ? max(110, 26 + 8.6 * CGFloat(sample.text.count)) : min(max(100 + 1.5 * CGFloat(sample.text.count), 150), 240)
                if !isLarge { minimum = 140 }
                isCut = sample.isCut || sample.text.count > 80 || sample.text.count(where: \.isNewline) > 2
            }
        }
        minimum = max(minimum, ClipFace.width(ofButtons: buttons(of: clip)) + 12)
        width = max(width, minimum)
    }

    /// Under the pointer: pin, ask and delete, the text without formatting, and the way to see it larger. On a picture that
    /// one has a corner of its own, where there is nothing to read.
    func buttons(of clip: Clip) -> Int { 3 + (clip.hasFormatting ? 1 : 0) + (isCut && look != .image ? 1 : 0) }
    static func width(ofButtons count: Int) -> CGFloat { NTheme.minimumTarget * CGFloat(count) + 4 }

    /// More than a tile can show. A page of text is not read to draw its first lines.
    static let sampleLength = 360

    /// The beginning, without empty lines. Code also loses the indentation that all of its lines share.
    static func sample(of text: String, isCode: Bool) -> (text: String, isCut: Bool) {
        let start = text.drop { $0.isWhitespace && (!isCode || $0.isNewline) }
        let head = start.prefix(sampleLength)
        let isCut = head.endIndex < start.endIndex
        var lines = head.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
        if isCode {
            let shared = lines.map { $0.prefix { $0 == " " || $0 == "\t" }.count }.min() ?? 0
            lines = lines.map { $0.dropFirst(shared) }
            return (lines.map { $0.replacing("\t", with: "  ") }.joined(separator: "\n"), isCut)
        }
        return (lines.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n"), isCut)
    }
}
