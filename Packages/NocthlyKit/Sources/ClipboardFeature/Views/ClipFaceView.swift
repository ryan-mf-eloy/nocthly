import CoreGraphics
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The thing itself, in a tile.
struct ClipFaceView: View {
    let clip: Clip
    let face: ClipFace
    /// What was searched for, which stands out.
    let words: [String]
    let pictures: ClipPictures
    let file: () -> URL?
    let size: CGSize

    var body: some View {
        switch face.look {
        case .text(let text, let isLarge):
            Text(found(ClipSearch.excerpt(of: clip.text, sample: text, words: words, isCode: false), style: isLarge ? .heading : .body))
                .nText(isLarge ? .heading : .body, dimmed).lineLimit(isLarge ? 1 : 3)
                .minimumScaleFactor(isLarge ? 0.8 : 1)
                .modifier(Inset())
        case .code(let text, let language):
            CodeText(text: ClipSearch.excerpt(of: clip.text, sample: text, words: words, isCode: true), language: language, words: words, size: 11)
                .lineLimit(3).lineSpacing(1.5)
                .modifier(Inset())
        case .link(let link, let title):
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    LinkMark(link: link, size: 15)
                    Text(found(link.host, style: .caption)).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
                }
                Text(found(title, style: .label)).nText(.label, dimmed).lineLimit(2)
            }
            .modifier(Inset())
        case .color(let value):
            Rectangle().fill(value.color)
                .overlay(alignment: .topLeading) {
                    Text(clip.text).font(NTypeface.mono(12.5, .medium)).foregroundStyle(value.ink).lineLimit(1).modifier(Inset())
                }
        case .image:
            ClipPicture(clip: clip, size: size, pictures: pictures, file: file)
        case .files(let files):
            VStack(alignment: .leading, spacing: 7) {
                FileStack(files: files)
                HStack(spacing: 5) {
                    Text(found(files.first?.lastPathComponent ?? "", style: .label)).nText(.label, dimmed).lineLimit(1).truncationMode(.middle)
                    if files.count > 1 { Text("+\(files.count - 1)").font(NTheme.Fonts.number(12)).foregroundStyle(NTheme.textSecondary).fixedSize() }
                }
            }
            .modifier(Inset())
        }
    }

    /// While searching, the words that were found are what is bright.
    private var dimmed: Color { words.isEmpty ? NTheme.textPrimary : NTheme.textPrimary.opacity(0.72) }

    private func found(_ text: String, style: NTextStyle) -> AttributedString { FoundText.mark(words, in: AttributedString(text), font: NTypeface.font(style.size, .semibold)) }

    private struct Inset: ViewModifier {
        func body(content: Content) -> some View {
            content.padding(.horizontal, 11).padding(.top, 10).frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

enum FoundText {
    /// Words that were searched for, bright and heavier.
    static func mark(_ words: [String], in text: AttributedString, font: Font) -> AttributedString {
        guard !words.isEmpty else { return text }
        var text = text
        let plain = String(text.characters)
        var strong = AttributeContainer()
        strong[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = font
        strong[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = NTheme.textPrimary
        for range in ClipSearch.ranges(of: words, in: plain) {
            let start = text.index(text.startIndex, offsetByCharacters: plain.distance(from: plain.startIndex, to: range.lowerBound))
            let end = text.index(start, offsetByCharacters: plain.distance(from: range.lowerBound, to: range.upperBound))
            text[start..<end].mergeAttributes(strong)
        }
        return text
    }
}

/// Code, with the light tints it has everywhere in the app.
struct CodeText: View {
    let text: String
    let language: String?
    var words: [String] = []
    let size: CGFloat

    var body: some View {
        Text(FoundText.mark(words, in: tinted, font: NTypeface.mono(size, .semibold))).font(NTypeface.mono(size))
    }

    private var tinted: AttributedString {
        var result = AttributedString()
        for token in CodeHighlighter.tokens(in: text, language: language) {
            var attributes = AttributeContainer()
            attributes[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = token.kind.color
            result += AttributedString(token.text, attributes: attributes)
        }
        return result
    }
}

/// The mark of a known service, or the initial of the site. Nothing is fetched, so nobody learns what was copied.
struct LinkMark: View {
    let link: ClipLink
    let size: CGFloat

    var body: some View {
        Group {
            if let service = link.service { ServiceIcon(id: service, name: link.host, size: size) } else { NAvatar(name: link.site, side: size) }
        }
        .accessibilityHidden(true)
    }
}

/// Up to three icons, each a little behind the one before.
struct FileStack: View {
    let files: [URL]
    var size: CGFloat = 32

    var body: some View {
        HStack(spacing: -size * 0.52) {
            ForEach(Array(files.prefix(3).enumerated()), id: \.offset) { index, file in
                FileIcon(url: file, size: size)
                    .scaleEffect(1 - CGFloat(index) * 0.1)
                    .opacity(1 - Double(index) * 0.22)
                    .zIndex(-Double(index))
            }
        }
        .frame(height: size)
        // The icons of files have air at the sides, and what lines up with the name is the drawing.
        .padding(.leading, -size * 0.1)
    }
}

/// An image that was copied, filling its place.
private struct ClipPicture: View {
    let clip: Clip
    let size: CGSize
    let pictures: ClipPictures
    let file: () -> URL?
    @State private var image: CGImage?
    @State private var isMissing = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        // An overlay takes no part in the layout: a picture cut at the sides would push its neighbours.
        Color.clear.overlay {
            if let image = image ?? pictures.ready(clip.id, side: side) {
                Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
            } else if isMissing {
                Image(systemName: "photo").font(NTheme.Fonts.symbol(20, weight: .light)).foregroundStyle(NTheme.textTertiary)
            }
        }
        .task(id: clip.id) {
            let image = await pictures.image(of: clip.id, side: side, url: file)
            guard !Task.isCancelled else { return }
            withAnimation(NMotion.fade) {
                self.image = image
                isMissing = image == nil
            }
        }
    }

    /// The longest side of a version that covers the tile without being blown up, in steps, so that a small change of
    /// width does not make another one.
    private var side: Int { Self.side(pixels: CGSize(width: clip.pixelWidth ?? 4, height: clip.pixelHeight ?? 3), filling: size, scale: scale) }

    static func side(pixels: CGSize, filling size: CGSize, scale: CGFloat) -> Int {
        let width = max(pixels.width, 1), height = max(pixels.height, 1)
        let fill = max(size.width / width, size.height / height) * max(scale, 1)
        return min(Int((max(width, height) * fill / 160).rounded(.up)) * 160, 1_600)
    }
}
