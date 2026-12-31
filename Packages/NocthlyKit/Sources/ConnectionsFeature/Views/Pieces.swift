import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The state of a connection in one small sign.
struct StatusSign: View {
    let state: ConnectionState

    var body: some View {
        Group {
            switch state.status {
            case .connecting, .authorizing: NSpinner(size: 11, color: NTheme.textSecondary)
            default: Circle().fill(color).frame(width: 7, height: 7)
            }
        }
        .frame(width: 12, height: 12)
        .accessibilityHidden(true)
    }

    private var color: Color {
        switch state.status {
        case .connected: NTheme.success
        case .failed: NTheme.danger
        case .disconnected, .connecting, .authorizing: NTheme.textTertiary
        }
    }
}

/// The look of a card that can be clicked or reached with the keyboard.
struct CardButtonStyle: ButtonStyle {
    let isHighlighted: Bool

    func makeBody(configuration: Configuration) -> some View {
        CardSurface(label: configuration.label, isPressed: configuration.isPressed, isHighlighted: isHighlighted)
    }
}

private struct CardSurface<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let isHighlighted: Bool
    @State private var isHovered = false
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        label
            .background(isHovered || isHighlighted ? NTheme.surfaceActive : NTheme.surface, in: shape)
            .overlay { if isHighlighted { shape.strokeBorder(NTheme.accent.opacity(0.8), lineWidth: 1.5) } }
            .contentShape(shape)
            .scaleEffect(isPressed && !reduceMotion ? 0.98 : 1)
            .onHover { isHovered = $0 }
            .animation(NMotion.hover, value: isHovered)
            .animation(NMotion.hover, value: isPressed)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }
}

extension CGFloat {
    /// Rows have room around their text for the highlight. Lists of them are wider than the page by as much, so the
    /// text lines up with everything else.
    static var rowInset: CGFloat { 10 }
}

/// A list that follows the cursor of the arrow keys. Rows need the item as their `id`, and everything else in it
/// needs `rowInset` at the sides.
struct CursorScroll<Item: Hashable, Content: View>: View {
    private let cursor: Item?
    private let content: Content

    init(_ cursor: Item?, @ViewBuilder content: () -> Content) {
        self.cursor = cursor
        self.content = content()
    }

    var body: some View {
        ScrollViewReader { proxy in
            NScroll { content }
                .onChange(of: cursor) { _, item in
                    if let item { proxy.scrollTo(item, anchor: nil) }
                }
        }
        .padding(.horizontal, -.rowInset)
        .takesKeys()
    }
}

extension View {
    /// Starts with the keyboard, so the arrows, Return and Esc work before anything is clicked.
    func takesKeys() -> some View { modifier(KeyTarget()) }
}

private struct KeyTarget: ViewModifier {
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .task { isFocused = true }
    }
}

/// A quiet paragraph beside a form.
struct SideNote: View {
    let title: String
    let text: String
    let symbol: String

    init(_ title: String, _ text: String, symbol: String) {
        self.title = title
        self.text = text
        self.symbol = symbol
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(NTheme.textSecondary).accessibilityHidden(true)
            Text(title).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
            Text(text).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineSpacing(2)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}

/// Text that has to be read exactly, such as a command: whole, however many lines it takes.
struct ExactText: View {
    let text: String

    init(_ text: String) { self.text = revealed(text) }

    var body: some View {
        Text(text)
            .font(NTheme.Fonts.code)
            .foregroundStyle(NTheme.textPrimary)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(NTheme.Space.m)
            .background(NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
    }
}
