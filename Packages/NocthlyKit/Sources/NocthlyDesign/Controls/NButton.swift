import NocthlyCore
import SwiftUI

/// A text button.
public struct NButton: View {
    public enum Kind: CaseIterable, Sendable {
        /// White. One per screen: the step that most people will take.
        case primary
        case secondary
        /// Quiet text until hovered.
        case ghost
        /// Takes something away. The text is red, the button is not: it must not call for the click.
        case danger
    }

    public enum Size: CaseIterable, Sendable {
        case small, regular, large

        var height: CGFloat {
            switch self {
            case .small: 28
            case .regular: 30
            case .large: 36
            }
        }

        var padding: CGFloat {
            switch self {
            case .small: 12
            case .regular: 14
            case .large: 22
            }
        }
    }

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    private let title: String
    private let symbol: String?
    private let service: String?
    private let kind: Kind
    private let size: Size
    private let isLoading: Bool
    private let fillsWidth: Bool
    private let action: @MainActor () -> Void

    /// - Parameters:
    ///   - symbol: SF Symbol shown before the title.
    ///   - service: catalog id of a service whose mark is shown before the title, instead of a symbol.
    ///   - isLoading: the title gives way to a spinner, the width stays, and clicks are ignored.
    ///   - fillsWidth: takes the whole width available.
    public init(
        _ title: String, symbol: String? = nil, service: String? = nil, kind: Kind = .secondary, size: Size = .regular,
        isLoading: Bool = false, fillsWidth: Bool = false, action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.symbol = symbol
        self.service = service
        self.kind = kind
        self.size = size
        self.isLoading = isLoading
        self.fillsWidth = fillsWidth
        self.action = action
    }

    public var body: some View {
        StatefulButton(action: { if !isLoading { action() } }) {
            HStack(spacing: 6) {
                if let service {
                    ServiceIcon(id: service, name: service, size: 15).accessibilityHidden(true)
                } else if let symbol {
                    Image(systemName: symbol).font(NTheme.Fonts.symbol(12.5, weight: .medium)).contentTransition(.symbolEffect(.replace))
                }
                Text(title).lineLimit(1).contentTransition(.opacity)
            }
            .nText(size == .large ? .title : .label)
            .opacity(isLoading ? 0 : 1)
            .scaleEffect(isLoading && !reduceMotion ? 0.92 : 1)
            .overlay { if isLoading { NSpinner(size: 14, color: foreground).transition(.opacity.combined(with: .scale(scale: 0.6))) } }
        } surface: { label, state in
            label
                .foregroundStyle(kind == .ghost && !state.isHovered ? NTheme.textSecondary : foreground)
                .padding(.horizontal, kind == .ghost ? NTheme.Space.s : size.padding)
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: size.height)
                .background(background(state), in: Capsule())
                .focusRing(state.isFocused, in: Capsule())
                .contentShape(Capsule())
                .scaleEffect(state.isPressed && !reduceMotion ? 0.97 : 1)
                .opacity(isEnabled || isLoading ? 1 : 0.38)
                .nAnimation(.press, value: state)
        }
        .nAnimation(.control, value: isLoading)
        .nAnimation(.control, value: title)
        .allowsHitTesting(!isLoading)
        .accessibilityLabel(title)
        .accessibilityValue(isLoading ? L("Carregando", "Loading") : "")
    }

    private var foreground: Color {
        switch kind {
        case .primary: NTheme.textOnLight
        case .secondary, .ghost: NTheme.textPrimary
        case .danger: NTheme.danger
        }
    }

    private func background(_ state: ControlState) -> Color {
        switch kind {
        case .primary: NTheme.textPrimary.opacity(state.isPressed ? 0.8 : state.isHovered ? 0.9 : 1)
        case .secondary, .danger: NTheme.textPrimary.opacity(state.isPressed ? 0.2 : state.isHovered ? 0.15 : 0.09)
        case .ghost: NTheme.textPrimary.opacity(state.isPressed ? 0.14 : state.isHovered ? 0.08 : 0)
        }
    }
}

/// A round button with just an icon. The label is spoken by VoiceOver and shown as an in-panel tooltip.
public struct NIconButton: View {
    public enum Kind: CaseIterable, Sendable {
        /// Quiet circle behind the icon.
        case surface
        /// Only the icon until hovered.
        case ghost
        /// White circle: send, stop.
        case primary
        case danger
    }

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    private let symbol: String
    private let label: String
    private let kind: Kind
    private let side: CGFloat
    private let isSelected: Bool
    private let isLoading: Bool
    private let action: @MainActor () -> Void

    /// - Parameters:
    ///   - symbol: SF Symbol name. When it changes, one symbol turns into the other.
    ///   - label: what the button does, in the interface language.
    ///   - side: diameter; never smaller than 28.
    ///   - isSelected: for buttons that stay on, like pin.
    public init(
        _ symbol: String, label: String, kind: Kind = .ghost, side: CGFloat = NTheme.minimumTarget,
        isSelected: Bool = false, isLoading: Bool = false, action: @escaping @MainActor () -> Void
    ) {
        self.symbol = symbol
        self.label = label
        self.kind = kind
        self.side = max(side, NTheme.minimumTarget)
        self.isSelected = isSelected
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        StatefulButton(action: { if !isLoading { action() } }) {
            if isLoading {
                NSpinner(size: side * 0.46, color: foreground(ControlState()))
            } else {
                Image(systemName: symbol)
                    .font(NTheme.Fonts.symbol(side * 0.48, weight: kind == .primary ? .medium : .regular))
                    .contentTransition(.symbolEffect(.replace))
            }
        } surface: { icon, state in
            icon
                .foregroundStyle(foreground(state))
                .frame(width: side, height: side)
                .background(background(state), in: Circle())
                .focusRing(state.isFocused, in: Circle())
                .contentShape(Circle())
                .scaleEffect(state.isPressed && !reduceMotion ? 0.9 : 1)
                .opacity(isEnabled || isLoading ? 1 : 0.35)
                .nAnimation(.press, value: state)
        }
        .nAnimation(.control, value: symbol)
        .nAnimation(.control, value: isLoading)
        .allowsHitTesting(!isLoading)
        .nTooltip(label)
        .accessibilityLabel(label)
        .accessibilityValue(isLoading ? L("Carregando", "Loading") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func foreground(_ state: ControlState) -> Color {
        switch kind {
        case .primary: NTheme.textOnLight
        case .danger: NTheme.danger
        case .surface: NTheme.textPrimary
        case .ghost: isSelected || state.isHovered ? NTheme.textPrimary : NTheme.textSecondary
        }
    }

    private func background(_ state: ControlState) -> Color {
        let lift = state.isPressed ? 0.12 : state.isHovered ? 0.06 : 0
        return switch kind {
        case .primary: NTheme.textPrimary.opacity(1 - lift * 1.6)
        case .surface, .danger: NTheme.textPrimary.opacity((isSelected ? 0.18 : 0.12) + lift)
        case .ghost: NTheme.textPrimary.opacity((isSelected ? 0.12 : 0) + lift * 1.4)
        }
    }
}
