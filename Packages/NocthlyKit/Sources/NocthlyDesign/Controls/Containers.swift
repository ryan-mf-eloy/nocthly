import NocthlyCore
import SwiftUI

/// A list row. With an action the whole row is a button; without one it is just a layout.
public struct NRow<Leading: View, Trailing: View, Actions: View>: View {
    private let title: String
    private let subtitle: String?
    private let isSelected: Bool
    private let showsDivider: Bool
    private let action: (@MainActor () -> Void)?
    private let leading: Leading
    private let trailing: Trailing
    private let actions: Actions
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nForcedState) private var forced

    /// - Parameters:
    ///   - showsDivider: hairline below, for lists without selection.
    ///   - action: click or Return.
    ///   - leading: an icon or image.
    ///   - trailing: part of the button when there is an action, so put only text or icons in it. Without an
    ///     action it can hold controls.
    ///   - actions: buttons that show up while the pointer is over the row or the row is selected.
    public init(
        _ title: String, subtitle: String? = nil, isSelected: Bool = false, showsDivider: Bool = false,
        action: (@MainActor () -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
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
                        .focusRing(state.isFocused, in: shape)
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            } else {
                content
            }
            if showsActions { actions.padding(.trailing, NTheme.Space.xs) }
        }
        .background(background, in: shape)
        .overlay(alignment: .bottom) {
            if showsDivider { Rectangle().fill(NTheme.line).frame(height: 1).padding(.leading, NTheme.Space.m) }
        }
        .opacity(isEnabled ? 1 : 0.4)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isHovered)
    }

    private var content: some View {
        HStack(spacing: NTheme.Space.m - 2) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NTheme.Fonts.label).foregroundStyle(NTheme.textPrimary).lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: NTheme.Space.s)
            trailing.font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
        }
        .padding(.horizontal, NTheme.Space.m - 2)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }

    private var hovered: Bool { forced?.isHovered ?? isHovered }
    private var showsActions: Bool { (hovered || isSelected) && isEnabled && Actions.self != EmptyView.self }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

    private var background: Color {
        if isSelected { return NTheme.surfaceActive }
        return action != nil && hovered && isEnabled ? NTheme.surface : .clear
    }
}

/// A quiet surface that groups content, with an optional glow of colour in one corner.
public struct NCard<Content: View>: View {
    private let tint: Color?
    private let padding: CGFloat
    private let content: Content

    public init(tint: Color? = nil, padding: CGFloat = NTheme.Space.l, @ViewBuilder content: () -> Content) {
        self.tint = tint
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(NTheme.surface)
                if let tint {
                    shape.fill(RadialGradient(
                        colors: [tint.opacity(0.32), tint.opacity(0.08), .clear], center: .topLeading,
                        startRadius: 0, endRadius: 280
                    ))
                }
            }
            .clipShape(shape)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }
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
            Text(title)
                .font(NTheme.Fonts.captionStrong)
                .foregroundStyle(NTheme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing
        }
        .frame(minHeight: 20)
    }
}

/// What a screen shows when it has nothing yet.
public struct NEmptyState: View {
    private let title: String
    private let message: String?
    private let symbol: String?
    private let actionTitle: String?
    private let action: (@MainActor () -> Void)?

    /// - Parameter symbol: SF Symbol; without one the Nocthly face is shown.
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
        VStack(spacing: NTheme.Space.m) {
            Group {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 26, weight: .regular))
                } else {
                    FaceView().frame(height: 34)
                }
            }
            .foregroundStyle(NTheme.textTertiary)
            .accessibilityHidden(true)
            VStack(spacing: NTheme.Space.xs) {
                Text(title).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
                if let message {
                    Text(message).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 320)
            if let actionTitle, let action {
                NButton(actionTitle, size: .small, action: action).padding(.top, NTheme.Space.xs)
            }
        }
        .padding(NTheme.Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A message that stays in the page: something failed, or needs attention.
public struct NBanner: View {
    public enum Kind: CaseIterable, Sendable {
        case info, success, warning, danger

        var color: Color {
            switch self {
            case .info: NTheme.accent
            case .success: NTheme.success
            case .warning: NTheme.warning
            case .danger: NTheme.danger
            }
        }

        var symbol: String {
            switch self {
            case .info: "info.circle.fill"
            case .success: "checkmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .danger: "xmark.octagon.fill"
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
            Image(systemName: kind.symbol).foregroundStyle(kind.color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NTheme.Fonts.label).foregroundStyle(NTheme.textPrimary)
                if let message {
                    Text(message).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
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
        .padding(.leading, NTheme.Space.m)
        .padding(.trailing, NTheme.Space.s)
        .padding(.vertical, NTheme.Space.s)
        .background(kind.color.opacity(0.13), in: RoundedRectangle(cornerRadius: NTheme.Radius.control + 2, style: .continuous))
    }
}
