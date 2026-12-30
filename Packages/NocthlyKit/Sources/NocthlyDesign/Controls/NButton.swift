import NocthlyCore
import SwiftUI

/// A text button.
public struct NButton: View {
    public enum Kind: CaseIterable, Sendable {
        /// White. One per screen.
        case primary
        case secondary
        /// No surface until hovered.
        case ghost
        case danger
    }

    public enum Size: CaseIterable, Sendable {
        case small, regular, large

        var height: CGFloat {
            switch self {
            case .small: 28
            case .regular: 32
            case .large: 40
            }
        }

        var padding: CGFloat {
            switch self {
            case .small: 12
            case .regular: 14
            case .large: 20
            }
        }

        var font: Font {
            switch self {
            case .small: .system(size: 12, weight: .medium)
            case .regular: NTheme.Fonts.label
            case .large: .system(size: 14, weight: .semibold)
            }
        }
    }

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    private let title: String
    private let symbol: String?
    private let kind: Kind
    private let size: Size
    private let isLoading: Bool
    private let fillsWidth: Bool
    private let action: @MainActor () -> Void

    /// - Parameters:
    ///   - symbol: SF Symbol shown before the title.
    ///   - isLoading: shows a spinner and ignores clicks.
    ///   - fillsWidth: takes the whole width available.
    public init(
        _ title: String, symbol: String? = nil, kind: Kind = .secondary, size: Size = .regular,
        isLoading: Bool = false, fillsWidth: Bool = false, action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.symbol = symbol
        self.kind = kind
        self.size = size
        self.isLoading = isLoading
        self.fillsWidth = fillsWidth
        self.action = action
    }

    public var body: some View {
        StatefulButton(action: { if !isLoading { action() } }) {
            HStack(spacing: 6) {
                if isLoading {
                    NSpinner(size: 12, color: foreground)
                } else if let symbol {
                    Image(systemName: symbol).imageScale(.small)
                }
                Text(title).lineLimit(1)
            }
            .font(size.font)
        } surface: { label, state in
            label
                .foregroundStyle(foreground)
                .padding(.horizontal, size.padding)
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: size.height)
                .background(background(state), in: Capsule())
                .focusRing(state.isFocused, in: Capsule())
                .contentShape(Capsule())
                .scaleEffect(state.isPressed && !reduceMotion ? 0.98 : 1)
                .opacity(isEnabled || isLoading ? 1 : 0.4)
                .animation(NMotion.hover, value: state)
        }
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
        case .primary: NTheme.textPrimary.opacity(state.isPressed ? 0.78 : state.isHovered ? 0.88 : 1)
        case .secondary: NTheme.textPrimary.opacity(state.isPressed ? 0.24 : state.isHovered ? 0.18 : 0.13)
        case .ghost: NTheme.textPrimary.opacity(state.isPressed ? 0.16 : state.isHovered ? 0.09 : 0)
        case .danger: NTheme.danger.opacity(state.isPressed ? 0.32 : state.isHovered ? 0.24 : 0.16)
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
    ///   - symbol: SF Symbol name.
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
                NSpinner(size: side * 0.42, color: foreground(ControlState()))
            } else {
                Image(systemName: symbol).font(.system(size: side * 0.43, weight: .medium))
            }
        } surface: { icon, state in
            icon
                .foregroundStyle(foreground(state))
                .frame(width: side, height: side)
                .background(background(state), in: Circle())
                .focusRing(state.isFocused, in: Circle())
                .contentShape(Circle())
                .scaleEffect(state.isPressed && !reduceMotion ? 0.94 : 1)
                .opacity(isEnabled || isLoading ? 1 : 0.35)
                .animation(NMotion.hover, value: state)
        }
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
        case .surface, .ghost: isSelected || state.isHovered ? NTheme.textPrimary : NTheme.textPrimary.opacity(0.78)
        }
    }

    private func background(_ state: ControlState) -> Color {
        let lift = state.isPressed ? 0.12 : state.isHovered ? 0.06 : 0
        return switch kind {
        case .primary: NTheme.textPrimary.opacity(1 - lift * 1.6)
        case .surface: NTheme.textPrimary.opacity((isSelected ? 0.18 : 0.09) + lift)
        case .ghost: NTheme.textPrimary.opacity((isSelected ? 0.13 : 0) + lift * 1.4)
        case .danger: NTheme.danger.opacity(0.16 + lift * 1.6)
        }
    }
}
