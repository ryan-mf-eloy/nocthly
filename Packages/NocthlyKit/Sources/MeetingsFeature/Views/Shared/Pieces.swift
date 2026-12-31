import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A clickable area that draws itself. For rows, pictures and texts that `NButton` does not cover.
struct QuietButton<Label: View>: View {
    @FocusState private var isFocused: Bool
    @State private var isHovered = false
    private let cornerRadius: CGFloat
    private let action: @MainActor () -> Void
    private let label: (Bool) -> Label

    /// - Parameter label: receives true while the pointer is over it.
    init(cornerRadius: CGFloat = NTheme.Radius.small, action: @escaping @MainActor () -> Void, @ViewBuilder label: @escaping (Bool) -> Label) {
        self.cornerRadius = cornerRadius
        self.action = action
        self.label = label
    }

    var body: some View {
        Button(action: action) { label(isHovered) }
            .buttonStyle(QuietButtonStyle())
            .focused($isFocused)
            .focusEffectDisabled()
            .onHover { isHovered = $0 }
            .focusRing(isFocused, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .animation(NMotion.hover, value: isHovered)
    }
}

private struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.65 : 1)
            .animation(NMotion.hover, value: configuration.isPressed)
    }
}

/// "23:58". Moves the transcript there.
struct MinuteButton: View {
    let time: TimeInterval
    let action: @MainActor () -> Void

    var body: some View {
        QuietButton(action: action) { isHovered in
            Text(MeetingText.stamp(time))
                .font(NTheme.Fonts.number(11, weight: .regular))
                .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.accentText)
                .frame(minHeight: NTheme.minimumTarget)
        }
        .accessibilityLabel(L("Ir para \(MeetingText.stamp(time))", "Go to \(MeetingText.stamp(time))"))
    }
}

/// A title that is written over where it stands.
struct EditableTitle: View {
    let title: String
    var style = NTextStyle.heading
    /// A picture of the field, empty, which otherwise takes a click.
    var showsField = false
    let onCommit: @MainActor (String) -> Void
    @State private var draft = ""
    @State private var isEditing = false
    @FocusState private var isFocused: Bool
    @Environment(\.nReturnKeyboard) private var returnKeyboard

    var body: some View {
        ZStack(alignment: .leading) {
            if isEditing || showsField { field } else { text }
        }
        .frame(minHeight: NTheme.minimumTarget)
        // The click that starts the editing is also the one that asks for the keyboard.
        .keyboardZone()
    }

    private var field: some View {
        NLineField(L("Título da reunião", "Meeting title"), text: $draft, focus: $isFocused)
            .nText(style, NTheme.textPrimary)
            .onSubmit {
                commit()
                returnKeyboard()
            }
            .onKeyPress(.escape) {
                isEditing = false
                return .handled
            }
            .suppressesSystemMenu()
            .task { isFocused = true }
            .onChange(of: isFocused) { _, focused in if !focused { commit() } }
            // The panel can close, or the meeting end, before the field gives up the focus.
            .onDisappear(perform: commit)
    }

    private var text: some View {
        QuietButton(action: begin) { isHovered in
            HStack(spacing: 6) {
                Text(title).nText(style, NTheme.textPrimary).lineLimit(1).minimumScaleFactor(0.88).truncationMode(.tail)
                Image(systemName: "pencil").font(NTheme.Fonts.symbol(11)).foregroundStyle(NTheme.textSecondary)
                    .opacity(isHovered ? 1 : 0)
            }
            .frame(minHeight: NTheme.minimumTarget)
        }
        .nTooltip(title)
        .accessibilityLabel(title)
        .accessibilityHint(L("Edita o título", "Edits the title"))
        .accessibilityAddTraits(.isHeader)
    }

    private func begin() {
        draft = title
        isEditing = true
    }

    private func commit() {
        guard isEditing else { return }
        isEditing = false
        onCommit(draft)
    }
}

/// Copies what it is given and says so for a moment.
struct CopyButton: View {
    let label: String
    let action: @MainActor () -> Void
    @State private var turn = 0
    @State private var isCopied = false

    var body: some View {
        NIconButton(isCopied ? "checkmark" : "doc.on.doc", label: isCopied ? L("Copiado", "Copied") : label) {
            action()
            turn += 1
        }
        .copyFeedback(turn: turn, isCopied: $isCopied)
    }
}

extension View {
    /// Keeps `isCopied` true for a moment after every turn.
    func copyFeedback(turn: Int, isCopied: Binding<Bool>) -> some View {
        task(id: turn) {
            guard turn > 0 else { return }
            isCopied.wrappedValue = true
            try? await Task.sleep(for: .seconds(1.4))
            if !Task.isCancelled { isCopied.wrappedValue = false }
        }
    }
}

/// Shows its content only when waiting takes long enough to be noticed.
struct DelayedAppear<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var isShown = false

    var body: some View {
        ZStack { if isShown { content().transition(.opacity) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                withAnimation(NMotion.fade) { isShown = true }
            }
    }
}

enum HighlightedText {
    /// Marks the words that were searched.
    static func make(_ text: String, query: String) -> AttributedString {
        let ranges = SearchHighlight.ranges(of: query, in: text)
        guard !ranges.isEmpty else { return AttributedString(text) }
        var mark = AttributeContainer()
        mark[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = NTheme.accent.opacity(0.5)
        mark[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = NTheme.textPrimary
        var result = AttributedString()
        var position = text.startIndex
        for range in ranges {
            result += AttributedString(String(text[position..<range.lowerBound]))
            result += AttributedString(String(text[range]), attributes: mark)
            position = range.upperBound
        }
        return result + AttributedString(String(text[position...]))
    }
}

/// Text in which the person's name lies on a pill of light.
struct CalledText: View {
    let text: String
    let ranges: [Range<String.Index>]
    /// May still change, so it is softer.
    var ending: String?

    /// Opacity of words that may still change.
    nonisolated static let draft = 0.45

    var body: some View {
        if ranges.isEmpty { ended(Text(text)) } else { ended(lit).textRenderer(NamePill()) }
    }

    private func ended(_ words: Text) -> Text {
        guard let ending, !ending.isEmpty else { return words }
        return Text("\(words)\(Text(verbatim: " " + ending).foregroundStyle(NTheme.textPrimary.opacity(Self.draft)))")
    }

    private var lit: Text {
        var result = Text(verbatim: "")
        var position = text.startIndex
        for range in ranges {
            let before = Text(verbatim: String(text[position..<range.lowerBound]))
            let name = Text(verbatim: String(text[range])).foregroundStyle(NTheme.textPrimary).customAttribute(CalledAttribute())
            result = Text("\(result)\(before)\(name)")
            position = range.upperBound
        }
        return Text("\(result)\(Text(verbatim: String(text[position...])))")
    }
}

private nonisolated struct CalledAttribute: TextAttribute {}

private nonisolated struct NamePill: TextRenderer {
    /// The pill is a little larger than the name, also at the edge of the text.
    var displayPadding: EdgeInsets { EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line where run[CalledAttribute.self] != nil {
                let pill = run.typographicBounds.rect.insetBy(dx: -3, dy: -1)
                context.fill(Path(roundedRect: pill, cornerRadius: NTheme.Radius.small), with: .color(NTheme.accent.opacity(0.34)))
            }
            context.draw(line)
        }
    }
}
