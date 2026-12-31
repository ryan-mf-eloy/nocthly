import NocthlyCore
import SwiftUI

/// A line half a point thick. It separates; it never encloses.
public struct NDivider: View {
    private let isVertical: Bool
    @Environment(\.displayScale) private var displayScale

    public init(isVertical: Bool = false) { self.isVertical = isVertical }

    public var body: some View {
        Rectangle()
            .fill(NTheme.line)
            .frame(width: isVertical ? thickness : nil, height: isVertical ? nil : thickness)
            .accessibilityHidden(true)
    }

    /// Never thinner than one pixel: on a display that is not Retina, half a point falls between two and is not drawn.
    private var thickness: CGFloat { max(NTheme.hairline, 1 / max(displayScale, 1)) }
}

/// A list row. With an action the whole row is a button; without one it is just a layout.
///
/// The text starts where the content of the screen starts. The highlight reaches a little beyond it on both sides.
public struct NRow<Leading: View, Trailing: View, Actions: View>: View {
    private let title: AttributedString
    private let subtitle: String?
    private let isInline: Bool
    private let isSelected: Bool
    private let showsDivider: Bool
    private let action: (@MainActor () -> Void)?
    private let leading: Leading
    private let trailing: Trailing
    private let actions: Actions
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nForcedState) private var forced
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    /// - Parameters:
    ///   - subtitle: what helps to tell this row from the others. Leave out what the person already knows.
    ///   - isInline: the subtitle goes beside the title instead of below it.
    ///   - showsDivider: hairline below, for lists without selection.
    ///   - action: click or Return.
    ///   - leading: an icon or image.
    ///   - trailing: part of the button when there is an action, so put only text or icons in it. Without an
    ///     action it can hold controls.
    ///   - actions: buttons that take the place of `trailing` while the pointer is over the row or the row is selected. With
    ///     VoiceOver, which has no pointer, they are always there, beside it.
    public init(
        _ title: String, subtitle: String? = nil, isInline: Bool = false, isSelected: Bool = false, showsDivider: Bool = false,
        action: (@MainActor () -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(
            attributed: AttributedString(title), subtitle: subtitle, isInline: isInline, isSelected: isSelected,
            showsDivider: showsDivider, action: action, leading: leading, trailing: trailing, actions: actions
        )
    }

    /// - Parameter attributed: a title with a part that stands out, such as what was searched for.
    public init(
        attributed title: AttributedString, subtitle: String? = nil, isInline: Bool = false, isSelected: Bool = false,
        showsDivider: Bool = false, action: (@MainActor () -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.isInline = isInline
        self.isSelected = isSelected
        self.showsDivider = showsDivider
        self.action = action
        self.leading = leading()
        self.trailing = trailing()
        self.actions = actions()
    }

    public var body: some View {
        HStack(spacing: NTheme.Space.xs) {
            if let action {
                StatefulButton(action: action) {
                    content
                } surface: { label, state in
                    label
                        .contentShape(Rectangle())
                        .opacity(state.isPressed ? 0.7 : 1)
                        .rowFocusRing(state.isFocused, in: shape, trailing: !showsActions)
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            } else {
                content
            }
            if showsActions { actions.transition(.opacity.combined(with: .offset(x: 6))) }
        }
        .background { shape.fill(background).padding(.horizontal, -NRowMetrics.bleed) }
        .overlay(alignment: .bottom) {
            if showsDivider { NDivider().opacity(hovered && action != nil ? 0 : 1) }
        }
        .opacity(isEnabled ? 1 : 0.38)
        .contentShape(Rectangle().inset(by: -NRowMetrics.bleed))
        .onHover { isHovered = $0 }
        .nAnimation(.press, value: showsActions)
        .nAnimation(.press, value: hovered)
        .nAnimation(.control, value: isSelected)
    }

    private var content: some View {
        HStack(spacing: NTheme.Space.m) {
            leading
            if isInline {
                HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.m - 2) { texts }
            } else {
                VStack(alignment: .leading, spacing: 1) { texts }
            }
            Spacer(minLength: NTheme.Space.s)
            if !showsActions || !isPointedOut { trailing.nText(.caption, NTheme.textTertiary) }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: NTheme.Space.row, alignment: .leading)
    }

    @ViewBuilder private var texts: some View {
        Text(title).nText(.body, NTheme.textPrimary).lineLimit(1)
        if let subtitle, !subtitle.isEmpty {
            Text(subtitle).nText(.caption, NTheme.textSecondary).lineLimit(1)
        }
    }

    private var hovered: Bool { forced?.isHovered ?? isHovered }
    private var isPointedOut: Bool { hovered || isSelected }
    private var showsActions: Bool { (isPointedOut || isVoiceOverOn) && isEnabled && Actions.self != EmptyView.self }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

    private var background: Color {
        if isSelected { return NTheme.textPrimary.opacity(0.1) }
        return NTheme.textPrimary.opacity(action != nil && hovered && isEnabled ? 0.07 : 0)
    }
}

nonisolated enum NRowMetrics {
    /// How far the highlight of a row goes beyond its text.
    static let bleed: CGFloat = 12
}

extension View {
    /// The focus ring of a whole row, at the edge of where its highlight goes and not against its text.
    /// - Parameter trailing: false when something else of the row follows.
    func rowFocusRing(_ isVisible: Bool, in shape: some InsettableShape, trailing: Bool = true) -> some View {
        // The ring itself goes a little further, and lists only have room for the highlight.
        let reach = NRowMetrics.bleed - NTheme.Space.xs, end = trailing ? reach : 0
        return padding(.leading, reach).padding(.trailing, end).focusRing(isVisible, in: shape)
            .padding(.leading, -reach).padding(.trailing, -end)
    }
}

/// A small caption above a group, with room for a control on the right.
public struct NSectionHeader<Trailing: View>: View {
    private let title: String
    private let trailing: Trailing

    public init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: NTheme.Space.s) {
            Text(title).nText(.caption, NTheme.textSecondary).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing
        }
        .frame(minHeight: 20)
    }
}

/// What a screen shows when it has nothing yet: one sentence and the way to start.
public struct NEmptyState: View {
    private let title: String
    private let message: String?
    private let symbol: String?
    private let actionTitle: String?
    private let action: (@MainActor () -> Void)?

    /// - Parameters:
    ///   - message: only when the title is not enough to know what to do.
    ///   - symbol: SF Symbol; without one the Nocthly face is shown.
    public init(
        _ title: String, message: String? = nil, symbol: String? = nil,
        actionTitle: String? = nil, action: (@MainActor () -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.symbol = symbol
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: NTheme.Space.l) {
            Group {
                if let symbol {
                    Image(systemName: symbol).font(NTheme.Fonts.symbol(26, weight: .light))
                } else {
                    NocthlyFace().frame(height: 32)
                }
            }
            .foregroundStyle(NTheme.textTertiary)
            .accessibilityHidden(true)
            VStack(spacing: NTheme.Space.xs + 2) {
                Text(title).nText(.heading, NTheme.textPrimary)
                if let message {
                    Text(message).nText(.body, NTheme.textSecondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 340)
            if let actionTitle, let action {
                NButton(actionTitle, kind: .primary, action: action)
            }
        }
        .padding(NTheme.Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A message that stays in the page: something failed, or needs attention. It lies on the panel like the rest.
public struct NBanner: View {
    public enum Kind: CaseIterable, Sendable {
        case info, success, warning, danger

        var color: Color {
            switch self {
            case .info: NTheme.textSecondary
            case .success: NTheme.success
            case .warning: NTheme.warning
            case .danger: NTheme.danger
            }
        }

        var symbol: String {
            switch self {
            case .info: "info.circle"
            case .success: "checkmark.circle"
            case .warning: "exclamationmark.triangle"
            case .danger: "exclamationmark.circle"
            }
        }
    }

    private let title: String
    private let message: String?
    private let kind: Kind
    private let actionTitle: String?
    private let action: (@MainActor () -> Void)?
    private let onClose: (@MainActor () -> Void)?

    public init(
        _ title: String, message: String? = nil, kind: Kind = .info, actionTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil, onClose: (@MainActor () -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.kind = kind
        self.actionTitle = actionTitle
        self.action = action
        self.onClose = onClose
    }

    public var body: some View {
        HStack(alignment: .center, spacing: NTheme.Space.m) {
            Image(systemName: kind.symbol).font(NTheme.Fonts.symbol(15)).foregroundStyle(kind.color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).nText(.body, NTheme.textPrimary)
                if let message {
                    Text(message).nText(.caption, NTheme.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let actionTitle, let action {
                NButton(actionTitle, size: .small, action: action)
            }
            if let onClose {
                NIconButton("xmark", label: L("Fechar aviso", "Dismiss"), action: onClose)
            }
        }
        .frame(minHeight: NTheme.Space.row)
    }
}
