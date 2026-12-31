import NocthlyCore
import NocthlyDesign
import SwiftUI

private nonisolated struct ScrollAnchorKey: EnvironmentKey {
    static let defaultValue: UnitPoint? = nil
}

nonisolated extension EnvironmentValues {
    /// Where a settings page starts. Only the scenes change it, to show the lower half of a long page.
    var settingsScrollAnchor: UnitPoint? {
        get { self[ScrollAnchorKey.self] }
        set { self[ScrollAnchorKey.self] = newValue }
    }
}

/// The scrolling column every section is written in.
struct SettingsPage<Content: View>: View {
    @Environment(\.settingsScrollAnchor) private var anchor
    @ViewBuilder let content: Content

    var body: some View {
        NScroll {
            VStack(alignment: .leading, spacing: NTheme.Space.xl) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
                .padding(.bottom, NTheme.Space.xxxl)
                // Room for the focus rings and the scroll indicator.
                .padding(.leading, 2)
                .padding(.trailing, NTheme.Space.s)
        }
        .defaultScrollAnchor(anchor)
    }
}

/// A titled surface with one line per setting and hairlines between them.
struct SettingsGroup<Content: View, Trailing: View>: View {
    let title: String?
    let footer: String?
    private let content: Content
    private let trailing: Trailing

    init(
        _ title: String? = nil, footer: String? = nil,
        @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.footer = footer
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            if let title {
                NSectionHeader(title) { trailing }.padding(.horizontal, NTheme.Space.xs)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { subviews in
                    ForEach(subviews) { subview in
                        if subview.id != subviews.first?.id {
                            Rectangle().fill(NTheme.line).frame(height: 1).padding(.leading, NTheme.Space.l)
                        }
                        subview
                    }
                }
            }
            .background(NTheme.surface, in: shape)
            if let footer { CaptionText(footer).padding(.horizontal, NTheme.Space.xs) }
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }
}

extension View {
    /// The margins of one line of a `SettingsGroup`.
    func settingsLine() -> some View {
        padding(.horizontal, NTheme.Space.l)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

/// A setting: what it is on the left and its control on the right.
struct SettingsRow<Leading: View, Trailing: View>: View {
    private let title: String
    private let detail: String?
    private let isWarning: Bool
    private let leading: Leading
    private let trailing: Trailing

    /// - Parameter isWarning: the detail is a problem.
    init(
        _ title: String, detail: String? = nil, isWarning: Bool = false,
        @ViewBuilder trailing: () -> Trailing, @ViewBuilder leading: () -> Leading = { EmptyView() }
    ) {
        self.title = title
        self.detail = detail
        self.isWarning = isWarning
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: NTheme.Space.m) {
            leading
            SettingsText(title, detail: detail, isWarning: isWarning)
            Spacer(minLength: NTheme.Space.s)
            trailing.layoutPriority(1)
        }
        .settingsLine()
    }
}

/// The title of a setting and its explanation.
struct SettingsText: View {
    let title: String
    let detail: String?
    let isWarning: Bool

    init(_ title: String, detail: String? = nil, isWarning: Bool = false) {
        self.title = title
        self.detail = detail
        self.isWarning = isWarning
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(NTheme.Fonts.body).foregroundStyle(NTheme.textPrimary)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(NTheme.Fonts.caption)
                    .foregroundStyle(isWarning ? NTheme.warning : NTheme.textSecondary)
                    .transition(.opacity)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// A quiet explanation, as tall as it needs.
struct CaptionText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(NTheme.Fonts.caption)
            .foregroundStyle(NTheme.textSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A problem explained right where it happened.
struct ProblemText: View {
    let message: String

    init(_ message: String) { self.message = message }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "exclamationmark.triangle.fill").imageScale(.small)
            Text(message).fixedSize(horizontal: false, vertical: true)
        }
        .font(NTheme.Fonts.caption)
        .foregroundStyle(NTheme.warning)
        .accessibilityElement(children: .combine)
        .transition(.opacity)
    }
}

/// A button whose surface answers to the pointer and to the keyboard focus.
struct SurfaceButton<Label: View>: View {
    @FocusState private var isFocused: Bool
    @State private var isHovered = false
    private let isSelected: Bool
    private let radius: CGFloat
    private let action: @MainActor () -> Void
    private let label: (Bool) -> Label

    /// - Parameter label: receives true while the pointer is over the button.
    init(
        isSelected: Bool = false, radius: CGFloat = NTheme.Radius.control, action: @escaping @MainActor () -> Void,
        @ViewBuilder label: @escaping (Bool) -> Label
    ) {
        self.isSelected = isSelected
        self.radius = radius
        self.action = action
        self.label = label
    }

    var body: some View {
        Button(action: action) { label(isHovered).contentShape(shape) }
            .buttonStyle(PressStyle())
            .focused($isFocused)
            .focusEffectDisabled()
            .overlay {
                if isFocused { shape.stroke(NTheme.accent, lineWidth: 2).padding(-2).allowsHitTesting(false) }
            }
            .onHover { isHovered = $0 }
            .animation(NMotion.hover, value: isHovered)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}

private struct PressStyle: ButtonStyle {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(NMotion.hover, value: configuration.isPressed)
    }
}

/// A link that opens in the browser.
struct LinkButton: View {
    let title: String
    let action: @MainActor () -> Void

    init(_ title: String, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        SurfaceButton(radius: NTheme.Radius.small, action: action) { isHovered in
            HStack(spacing: 3) {
                Text(title).underline(isHovered)
                Image(systemName: "arrow.up.right").font(.system(size: 8, weight: .semibold))
            }
            .font(NTheme.Fonts.caption)
            .foregroundStyle(NTheme.accentText)
            .padding(.vertical, 3)
        }
        .accessibilityAddTraits(.isLink)
    }
}
