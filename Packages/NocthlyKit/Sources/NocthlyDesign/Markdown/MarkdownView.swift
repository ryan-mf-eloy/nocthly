import NocthlyCore
import SwiftUI

/// Markdown drawn with Nocthly's type and colours. Made for text that is still being written: only the last block
/// is read and drawn again when more text arrives.
///
/// Images are shown as links and only web and mail addresses open, because the text may come from other people.
public struct MarkdownView: View {
    private let text: String
    private let isStreaming: Bool
    private let onCopy: ((String) -> Void)?
    private let onOpen: ((URL) -> Void)?
    @State private var session = MarkdownSession()

    /// - Parameters:
    ///   - isStreaming: true while more text is coming.
    ///   - onCopy: receives the code of a block. Without it, blocks have no copy button.
    ///   - onOpen: receives the address of a clicked link. Without it, links open in the default browser.
    public init(
        _ text: String, isStreaming: Bool = false,
        onCopy: ((String) -> Void)? = nil, onOpen: ((URL) -> Void)? = nil
    ) {
        self.text = text
        self.isStreaming = isStreaming
        self.onCopy = onCopy
        self.onOpen = onOpen
    }

    public var body: some View {
        MarkdownBlocks(
            blocks: session.update(text, onCopy: onCopy, onOpen: onOpen), canCopy: onCopy != nil, isGrowing: isStreaming
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(NTheme.Fonts.body)
        .foregroundStyle(NTheme.textPrimary)
        .tint(NTheme.accentText)
        .textSelection(.enabled)
        .suppressesSystemMenu()
        .environment(\.openURL, session.openURL)
        .environment(\.nMarkdownSession, session)
    }
}

/// Keeps the parsed blocks and the current closures, so views below do not change when only the closures do.
final class MarkdownSession {
    private var parser = MarkdownParser()
    private var onCopy: ((String) -> Void)?
    private var onOpen: ((URL) -> Void)?

    private(set) lazy var openURL = OpenURLAction { [weak self] url in
        guard LinkPolicy.allows(url) else { return .discarded }
        guard let onOpen = self?.onOpen else { return .systemAction }
        onOpen(url)
        return .handled
    }

    func update(_ text: String, onCopy: ((String) -> Void)?, onOpen: ((URL) -> Void)?) -> [MarkdownBlock] {
        self.onCopy = onCopy
        self.onOpen = onOpen
        return parser.update(text)
    }

    func copy(_ code: String) { onCopy?(code) }
}

private nonisolated struct MarkdownSessionKey: EnvironmentKey {
    static let defaultValue: MarkdownSession? = nil
}

nonisolated extension EnvironmentValues {
    fileprivate var nMarkdownSession: MarkdownSession? {
        get { self[MarkdownSessionKey.self] }
        set { self[MarkdownSessionKey.self] = newValue }
    }
}

enum MarkdownStyle {
    static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .system(size: 17, weight: .semibold)
        case 2: NTheme.Fonts.title
        default: NTheme.Fonts.headline
        }
    }

    static func codeColor(_ kind: CodeHighlighter.Kind) -> Color {
        switch kind {
        case .plain: NTheme.textPrimary.opacity(0.88)
        case .keyword: NColorValue(red: 0.76, green: 0.68, blue: 1).color
        case .string: NColorValue(red: 0.55, green: 0.86, blue: 0.68).color
        case .comment: NTheme.textPrimary.opacity(0.5)
        case .number: NColorValue(red: 0.98, green: 0.78, blue: 0.47).color
        case .type: NColorValue(red: 0.52, green: 0.80, blue: 0.96).color
        }
    }

    /// - Parameter font: base font; styles are applied on top of it.
    static func attributed(_ text: MarkdownText, font: Font) -> AttributedString {
        var result = AttributedString()
        for run in text.runs {
            var attributes = AttributeContainer()
            var runFont = run.style.contains(.code) ? NTheme.Fonts.code : font
            if run.style.contains(.bold) { runFont = runFont.weight(.semibold) }
            if run.style.contains(.italic) { runFont = runFont.italic() }
            attributes[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = runFont
            if run.style.contains(.code) {
                attributes[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = NTheme.surfaceActive
            }
            if run.style.contains(.strikethrough) {
                attributes[AttributeScopes.SwiftUIAttributes.StrikethroughStyleAttribute.self] = .single
            }
            if let link = run.link {
                attributes[AttributeScopes.FoundationAttributes.LinkAttribute.self] = link
                attributes[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = NTheme.accentText
                attributes[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] = .single
            }
            result += AttributedString(run.text, attributes: attributes)
        }
        return result
    }

    static func attributed(code: String, language: String?) -> AttributedString {
        var result = AttributedString()
        for token in CodeHighlighter.tokens(in: code, language: language) {
            var attributes = AttributeContainer()
            attributes[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = codeColor(token.kind)
            result += AttributedString(token.text, attributes: attributes)
        }
        return result
    }
}

private struct MarkdownBlocks: View {
    let blocks: [MarkdownBlock]
    var canCopy = false
    var isGrowing = false
    var spacing: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                MarkdownBlockView(
                    block: block, isFirst: index == 0, canCopy: canCopy, isGrowing: isGrowing && index == blocks.count - 1
                )
                .equatable()
            }
        }
    }
}

private struct MarkdownBlockView: View, nonisolated Equatable {
    let block: MarkdownBlock
    let isFirst: Bool
    let canCopy: Bool
    let isGrowing: Bool

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.block == rhs.block && lhs.isFirst == rhs.isFirst && lhs.canCopy == rhs.canCopy && lhs.isGrowing == rhs.isGrowing
    }

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(MarkdownStyle.attributed(text, font: MarkdownStyle.headingFont(level)))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, isFirst ? 0 : level < 3 ? 8 : 4)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            Text(MarkdownStyle.attributed(text, font: NTheme.Fonts.body))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        case .code(let language, let code):
            CodeBlock(language: language, code: code, canCopy: canCopy, isGrowing: isGrowing)
        case .quote(let blocks):
            MarkdownBlocks(blocks: blocks, canCopy: canCopy, isGrowing: isGrowing, spacing: 6)
                .foregroundStyle(NTheme.textSecondary)
                .padding(.leading, NTheme.Space.m)
                .overlay(alignment: .leading) { Capsule().fill(NTheme.textTertiary).frame(width: 3) }
        case .list(let list):
            ListBlock(list: list, canCopy: canCopy, isGrowing: isGrowing)
        case .table(let table):
            DataTable(table: table)
        case .image(let alt, let url):
            ImageLink(alt: alt, url: url)
        case .rule:
            Rectangle().fill(NTheme.line).frame(height: 1).padding(.vertical, 4).accessibilityHidden(true)
        }
    }
}

private struct ListBlock: View {
    let list: MarkdownList
    let canCopy: Bool
    let isGrowing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(list.items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    marker(for: item, at: index).frame(minWidth: markerWidth, alignment: .trailing)
                    MarkdownBlocks(
                        blocks: item.blocks, canCopy: canCopy, isGrowing: isGrowing && index == list.items.count - 1, spacing: 5
                    )
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder
    private func marker(for item: MarkdownList.Item, at index: Int) -> some View {
        if let isChecked = item.isChecked {
            Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                .font(.system(size: 12))
                .foregroundStyle(isChecked ? NTheme.accent : NTheme.textSecondary)
                .accessibilityLabel(isChecked ? L("Feito", "Done") : L("Por fazer", "To do"))
        } else if let start = list.start {
            Text(verbatim: "\(start + index).").font(NTheme.Fonts.number(weight: .regular)).foregroundStyle(NTheme.textSecondary)
        } else {
            Text(verbatim: "•").foregroundStyle(NTheme.textSecondary).accessibilityHidden(true)
        }
    }

    /// Room for the longest number, so the text of every item starts at the same place.
    private var markerWidth: CGFloat {
        guard let start = list.start else { return 12 }
        return CGFloat("\(start + list.items.count - 1)".count) * 8 + 5
    }
}

private struct CodeBlock: View {
    /// Colouring a long block again on every new word would be wasted work; it is coloured once it is complete.
    private static let growingLimit = 4_000

    let language: String?
    let code: String
    let canCopy: Bool
    let isGrowing: Bool
    @Environment(\.nMarkdownSession) private var session
    @State private var copies = 0
    @State private var hasCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language ?? L("código", "code")).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                Spacer()
                if canCopy {
                    NIconButton(
                        hasCopied ? "checkmark" : "doc.on.doc",
                        label: hasCopied ? L("Copiado", "Copied") : L("Copiar código", "Copy code"), kind: .ghost
                    ) {
                        session?.copy(code)
                        copies += 1
                    }
                }
            }
            .frame(minHeight: NTheme.minimumTarget)
            .padding(.leading, NTheme.Space.m)
            .padding(.trailing, NTheme.Space.xs)
            NScroll(.horizontal) {
                Text(highlighted)
                    .font(NTheme.Fonts.code)
                    .lineSpacing(3)
                    .fixedSize()
                    .padding(.horizontal, NTheme.Space.m)
                    .padding(.bottom, NTheme.Space.m)
            }
        }
        .background(NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.control + 2, style: .continuous))
        .task(id: copies) {
            guard copies > 0 else { return }
            hasCopied = true
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { hasCopied = false }
        }
    }

    private var highlighted: AttributedString {
        let isPlain = isGrowing && code.utf8.count > Self.growingLimit
        return MarkdownStyle.attributed(code: code, language: isPlain ? nil : language)
    }
}

private struct ImageLink: View {
    let alt: String
    let url: URL?
    @Environment(\.openURL) private var openURL

    var body: some View {
        let title = alt.isEmpty ? url?.lastPathComponent ?? L("Imagem", "Image") : alt
        if let url {
            NButton(title, symbol: "photo", kind: .secondary, size: .small) { openURL(url) }
                .accessibilityHint(L("Abre a imagem no navegador", "Opens the image in the browser"))
        } else {
            Label(title, systemImage: "photo").font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
        }
    }
}

/// A table that scrolls sideways when it does not fit.
struct DataTable: View {
    let table: MarkdownTable

    var body: some View {
        NScroll(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(table.header.enumerated()), id: \.offset) { column, text in
                        cell(text, font: NTheme.Fonts.captionStrong, column: column)
                            .foregroundStyle(NTheme.textSecondary)
                            .gridColumnAlignment(alignment(of: column))
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                    Rectangle().fill(NTheme.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, text in
                            cell(text, font: NTheme.Fonts.body, column: column)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .background(NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.control + 2, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.control + 2, style: .continuous))
    }

    private func cell(_ text: MarkdownText, font: Font, column: Int) -> some View {
        FitWidth(maximum: 260) {
            Text(MarkdownStyle.attributed(text, font: font))
                .multilineTextAlignment(textAlignment(of: column))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, NTheme.Space.m)
        .padding(.vertical, 7)
    }

    private func alignment(of column: Int) -> HorizontalAlignment {
        switch table.alignments[column] {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private func textAlignment(of column: Int) -> TextAlignment {
        switch table.alignments[column] {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}
