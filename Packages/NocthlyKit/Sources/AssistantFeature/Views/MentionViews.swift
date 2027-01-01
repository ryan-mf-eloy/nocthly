import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What an "@" can point to, over the field. The keys stay in the field: arrows choose, and Return or Tab takes one.
struct MentionList: View {
    private static let row: CGFloat = 30
    private static let most = 7

    let model: MentionModel
    let onChoose: @MainActor (MessageReference) -> Void
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        NScroll(position: $position) {
            VStack(spacing: 0) {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in row(item, index) }
            }
            .padding(NTheme.Space.xs)
        }
        .frame(width: 340, height: CGFloat(min(model.items.count, Self.most)) * Self.row + 2 * NTheme.Space.xs)
        .floatingSurface()
        .onChange(of: model.selection) { _, new in
            position.scrollTo(y: max(CGFloat(new - Self.most + 2) * Self.row, 0))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("O que citar", "What to mention"))
    }

    private func row(_ item: MessageReference, _ index: Int) -> some View {
        Button { onChoose(item) } label: {
            HStack(spacing: NTheme.Space.s) {
                ServiceIcon(id: item.iconID, name: item.name, size: 15).frame(width: 20).accessibilityHidden(true)
                Text(item.name).nText(.body, NTheme.textPrimary).lineLimit(1).layoutPriority(1)
                Spacer(minLength: NTheme.Space.s)
                Text(item.kind == .skill ? item.kindName : item.summary).nText(.caption, NTheme.textSecondary).lineLimit(1)
            }
            .padding(.horizontal, NTheme.Space.s)
            .frame(height: Self.row)
            .background(NTheme.textPrimary.opacity(model.selection == index ? 0.1 : 0), in: RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { model.point(at: index) } }
        .accessibilityAddTraits(model.selection == index ? .isSelected : [])
    }
}

/// A question with what it points to inside the sentence, each one a click away.
struct MentionedText: View {
    private nonisolated struct Word: Hashable {
        enum Content: Hashable { case text(String), reference(MessageReference), newline }
        var content: Content
    }

    private static let line: CGFloat = 20
    private let text: String
    private let words: [Word]
    private let lines: Int?
    private let onOpen: @MainActor (MessageReference) -> Void

    init(_ text: String, _ references: [MessageReference], lines: Int?, onOpen: @escaping @MainActor (MessageReference) -> Void) {
        self.text = text
        self.lines = lines
        self.onOpen = onOpen
        words = MentionText.pieces(of: text, references).flatMap { piece -> [Word] in
            switch piece {
            case .reference(let reference): [Word(content: .reference(reference))]
            case .text(let text): Self.words(of: text)
            }
        }
    }

    var body: some View {
        WordFlow(lineHeight: Self.line, lines: lines) {
            ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                switch word.content {
                case .text(let text): Text(verbatim: text).nText(.body, NTheme.textPrimary).fixedSize()
                case .reference(let reference): NMentionPill(reference) { onOpen(reference) }
                case .newline: Color.clear.frame(width: 0, height: 0).layoutValue(key: WordFlow.Breaks.self, value: true)
                }
            }
        }
        .clipped()
        .accessibilityElement(children: .contain)
    }

    /// Each with the space after it, so that it is not drawn at the start of a line.
    private nonisolated static func words(of text: String) -> [Word] {
        var words: [Word] = [], current = ""
        for character in text {
            if character.isNewline {
                if !current.isEmpty { words.append(Word(content: .text(current))) }
                words.append(Word(content: .newline))
                current = ""
            } else if !character.isWhitespace, current.last?.isWhitespace == true {
                words.append(Word(content: .text(current)))
                current = String(character)
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { words.append(Word(content: .text(current))) }
        return words
    }
}

/// Words in lines, as text goes.
nonisolated struct WordFlow: Layout {
    struct Breaks: LayoutValueKey { static let defaultValue = false }

    var lineHeight: CGFloat
    /// The most that is shown.
    var lines: Int?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let (places, count) = places(of: subviews, width: proposal.width ?? .infinity)
        return CGSize(width: places.map(\.maxX).max() ?? 0, height: CGFloat(min(count, lines ?? count)) * lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for (subview, place) in zip(subviews, places(of: subviews, width: bounds.width).0) {
            subview.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.midY), anchor: .leading, proposal: ProposedViewSize(place.size))
        }
    }

    private func places(of subviews: Subviews, width: CGFloat) -> ([CGRect], Int) {
        Self.places(subviews.map { ($0.sizeThatFits(.unspecified).width, $0[Breaks.self]) }, width: width, lineHeight: lineHeight)
    }

    static func places(_ words: [(width: CGFloat, breaks: Bool)], width: CGFloat, lineHeight: CGFloat) -> ([CGRect], Int) {
        var x: CGFloat = 0, line = 0
        let places = words.map { word -> CGRect in
            // Half a point of rounding must not send the last word down.
            if x > 0, x + word.width > width + 0.5 { (x, line) = (0, line + 1) }
            let place = CGRect(x: x, y: CGFloat(line) * lineHeight, width: min(word.width, width), height: lineHeight)
            x += word.width
            if word.breaks { (x, line) = (0, line + 1) }
            return place
        }
        return (places, line + 1)
    }
}
