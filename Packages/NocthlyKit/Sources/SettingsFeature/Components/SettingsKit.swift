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

/// The scrolling column every section is written in. Goes to the setting that was searched for.
struct SettingsPage<Content: View>: View {
    @Environment(\.settingsScrollAnchor) private var anchor
    @Environment(\.soughtSetting) private var sought
    @ViewBuilder let content: Content

    /// Room at the sides for the highlight of a row, which goes beyond its text.
    static var bleed: CGFloat { NTheme.Space.m }

    var body: some View {
        ScrollViewReader { scroll in
            NScroll {
                VStack(alignment: .leading, spacing: NTheme.Space.xl) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, NTheme.Space.xxl)
                    .padding(.leading, Self.bleed)
                    .padding(.trailing, NTheme.Space.inset)
            }
            .defaultScrollAnchor(anchor)
            .task(id: sought) {
                guard let sought else { return }
                // A page that has just come in has no places yet, nor has a part that was folded.
                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
                withAnimation(NMotion.page.animation()) { scroll.scrollTo(sought, anchor: .center) }
            }
        }
    }
}

/// Lines one below the other with a hairline between them, straight on the panel.
struct SettingsLines<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(subviews) { subview in
                    if subview.id != subviews.first?.id { NDivider() }
                    subview
                }
            }
        }
    }
}

/// Settings that belong together, with a small caption when it says something the lines do not.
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
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            if let title { NSectionHeader(title) { trailing } }
            SettingsLines { content }
            if let footer { CaptionText(footer) }
        }
    }
}

extension View {
    /// The height of one line of a `SettingsGroup`.
    func settingsLine() -> some View {
        padding(.vertical, NTheme.Space.xs + 2).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

/// A setting: what it is on the left and its control on the right.
struct SettingsRow<Leading: View, Trailing: View>: View {
    private let title: String
    private let detail: String?
    private let isWarning: Bool
    private let leading: Leading
    private let trailing: Trailing

    /// - Parameters:
    ///   - detail: only for a consequence the person could not guess, or the state of something.
    ///   - isWarning: the detail is a problem.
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

/// The name of a setting and, below it, its consequence.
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
        VStack(alignment: .leading, spacing: 1) {
            Text(title).nText(.body, NTheme.textPrimary)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .nText(.caption, isWarning ? NTheme.warning : NTheme.textSecondary)
                    .contentTransition(.opacity)
                    .transition(.opacity)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// What few people change, behind one line. Search opens it when the setting is inside.
struct SettingsFoldRow<Content: View>: View {
    let title: String
    /// What is inside, in a word or a number.
    var value: String?
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SurfaceButton { isOpen.toggle() } label: { isHovered in
                HStack(spacing: NTheme.Space.s) {
                    Text(title).nText(.body, NTheme.textPrimary)
                    Spacer(minLength: NTheme.Space.s)
                    if let value, !isOpen { Text(value).nText(.caption, NTheme.textSecondary).lineLimit(1).transition(.opacity) }
                    Image(systemName: "chevron.right")
                        .font(NTheme.Fonts.symbol(10, weight: .medium))
                        .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 16)
                }
                .settingsLine()
            }
            .accessibilityValue(isOpen ? L("aberto", "expanded") : L("fechado", "collapsed"))
            if isOpen {
                VStack(spacing: 0) {
                    NDivider()
                    SettingsLines { content }
                }
                .padding(.leading, NTheme.Space.l)
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .nAnimation(.control, value: isOpen)
    }
}

/// A quiet explanation, as tall as it needs.
struct CaptionText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .nText(.caption, NTheme.textSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A problem explained right where it happened.
struct ProblemText: View {
    let message: String

    init(_ message: String) { self.message = message }

    var body: some View {
        Text(message)
            .nText(.caption, NTheme.warning)
            .fixedSize(horizontal: false, vertical: true)
            .transition(.opacity)
    }
}

/// A button whose looks are the content's own. It answers to the pointer and shows the keyboard focus.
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
            .focusRing(isFocused, in: shape)
            .onHover { isHovered = $0 }
            .animation(NMotion.hover, value: isHovered)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(NMotion.hover, value: configuration.isPressed)
    }
}

/// Words that lead somewhere: another page, or the browser.
struct LinkButton: View {
    let title: String
    let isExternal: Bool
    let action: @MainActor () -> Void

    init(_ title: String, isExternal: Bool = true, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.isExternal = isExternal
        self.action = action
    }

    var body: some View {
        SurfaceButton(radius: NTheme.Radius.small, action: action) { isHovered in
            HStack(spacing: 3) {
                Text(title)
                if isExternal { Image(systemName: "arrow.up.right").font(NTheme.Fonts.symbol(8, weight: .medium)) }
            }
            .nText(.caption, isHovered ? NTheme.textPrimary : NTheme.textSecondary)
            .frame(minHeight: NTheme.minimumTarget)
        }
        .accessibilityAddTraits(isExternal ? .isLink : [])
    }
}
