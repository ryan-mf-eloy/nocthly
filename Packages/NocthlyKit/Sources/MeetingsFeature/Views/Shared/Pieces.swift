import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A clickable area that draws itself. For rows and texts that `NButton` does not cover.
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
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(NTheme.accent, lineWidth: 2).padding(-2).allowsHitTesting(false)
                }
            }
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
                .font(NTheme.Fonts.number(11))
                .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.accentText)
                .padding(.horizontal, 5)
                .frame(minHeight: 18)
                .background(NTheme.textPrimary.opacity(isHovered ? 0.13 : 0), in: RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
        }
        .accessibilityLabel(L("Ir para \(MeetingText.stamp(time))", "Go to \(MeetingText.stamp(time))"))
    }
}

/// The first line of every screen: way back and title on the left, actions on the right. The middle stays free, because
/// it may sit beside the camera housing.
struct ScreenHeader<Leading: View, Trailing: View>: View {
    private let gap: CGFloat
    private let leading: Leading
    private let trailing: Trailing

    init(gap: CGFloat, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.gap = gap
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: NTheme.Space.s) { leading }.frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: gap, height: 1)
            HStack(spacing: NTheme.Space.s) { trailing }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: 32)
    }
}

struct BackButton: View {
    let action: @MainActor () -> Void

    var body: some View {
        NIconButton("chevron.left", label: L("Voltar para a lista", "Back to the list"), kind: .surface, action: action)
            .keyboardShortcut("[")
    }
}

/// A title that turns into a field when clicked.
struct EditableTitle: View {
    let title: String
    let onCommit: @MainActor (String) -> Void
    @State private var draft = ""
    @State private var isEditing = false
    @State private var isFocused = false

    var body: some View {
        if isEditing {
            NTextField(L("Título da reunião", "Meeting title"), text: $draft, autofocus: true, isFocused: $isFocused, onSubmit: commit)
            .onKeyPress(.escape) {
                isEditing = false
                return .handled
            }
            .onChange(of: isFocused) { _, focused in if !focused { commit() } }
        } else {
            QuietButton(action: begin) { isHovered in
                HStack(spacing: 6) {
                    Text(title).font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary).lineLimit(1).truncationMode(.tail)
                    Image(systemName: "pencil").font(.system(size: 11, weight: .medium)).foregroundStyle(NTheme.textSecondary)
                        .opacity(isHovered ? 1 : 0)
                }
                .frame(minHeight: NTheme.minimumTarget)
            }
            .nTooltip(title)
            .accessibilityLabel(title)
            .accessibilityHint(L("Edita o título", "Edits the title"))
            .accessibilityAddTraits(.isHeader)
        }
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

/// A square that fills with a check mark, with its text.
struct CheckBox: View {
    let isOn: Bool
    var size: CGFloat = 18

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
            .fill(isOn ? NTheme.textPrimary : NTheme.surface)
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                    .strokeBorder(NTheme.textPrimary.opacity(isOn ? 0 : 0.38), lineWidth: 1.5)
            }
            .overlay {
                Image(systemName: "checkmark").font(.system(size: size * 0.55, weight: .bold)).foregroundStyle(NTheme.textOnLight)
                    .opacity(isOn ? 1 : 0).scaleEffect(isOn ? 1 : 0.5)
            }
            .frame(width: size, height: size)
            .nAnimation(.control, value: isOn)
            .accessibilityHidden(true)
    }
}

/// The column beside the text. It moves to what has just shown up there.
struct SideScroll<Content: View>: View {
    /// Identities of the views that matter most, `nil` for the ones that are not there.
    let newest: [UUID?]
    @ViewBuilder let content: () -> Content
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            NScroll {
                VStack(alignment: .leading, spacing: NTheme.Space.l) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, NTheme.Space.s)
            }
            .onChange(of: newest) { old, new in
                guard let id = zip(old, new).first(where: { $0 != $1 && $1 != nil })?.1 else { return }
                withAnimation(NMotion.route.animation(reduced: reduceMotion)) { proxy.scrollTo(id, anchor: .top) }
            }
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

extension TranscriptSpeaker {
    /// A steady colour per person.
    var color: Color {
        switch self {
        case .me: NTheme.accentText
        case .named(let name): ServiceIcon.tint(id: nil, name: name)
        case .others: NTheme.textSecondary
        }
    }
}

/// The app the meeting happened in.
struct MeetingAppIcon: View {
    let appName: String
    var size: CGFloat = 26

    var body: some View {
        ServiceIcon(id: appName.isEmpty ? "meetings" : nil, name: appName.isEmpty ? L("Reunião", "Meeting") : appName, size: size)
    }
}
