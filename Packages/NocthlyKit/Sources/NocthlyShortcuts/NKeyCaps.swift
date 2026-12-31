import NocthlyDesign
import SwiftUI

/// A shortcut drawn as the keys of a keyboard.
public struct NKeyCaps: View {
    public enum Size: Sendable {
        case small, regular, large

        var side: CGFloat {
            switch self {
            case .small: 20
            case .regular: 22
            case .large: 52
            }
        }

        var font: Font {
            switch self {
            case .small: NTheme.Fonts.captionStrong
            case .regular: .system(size: 12, weight: .semibold)
            case .large: .system(size: 22, weight: .medium)
            }
        }

        var radius: CGFloat { self == .large ? 13 : NTheme.Radius.small }
        var spacing: CGFloat { self == .large ? NTheme.Space.s : 3 }
        var padding: CGFloat { self == .large ? NTheme.Space.l : 6 }
    }

    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    private let keys: [String]
    private let size: Size
    private let isPressed: Bool

    /// - Parameters:
    ///   - keys: one entry per key, e.g. from `HotkeyStore.keys(for:)`.
    ///   - isPressed: sinks the keys and lights them up.
    public init(_ keys: [String], size: Size = .regular, isPressed: Bool = false) {
        self.keys = keys
        self.size = size
        self.isPressed = isPressed
    }

    public var body: some View {
        HStack(spacing: size.spacing) {
            ForEach(Array(keys.enumerated()), id: \.offset) { index, key in
                cap(key)
                    .nAnimation(.compact, value: isPressed)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity))
                    .zIndex(Double(index))
            }
        }
        .nAnimation(.control, value: keys)
        .accessibilityElement()
        .accessibilityLabel(ShortcutKeys.spoken(keys))
    }

    private func cap(_ key: String) -> some View {
        Text(key)
            .font(size.font)
            .lineLimit(1)
            .foregroundStyle(NTheme.textPrimary)
            .padding(.horizontal, key.count > 1 ? size.padding : 0)
            .frame(minWidth: size.side, minHeight: size.side)
            .background(isPressed ? NTheme.accent : NTheme.surfaceActive, in: shape)
            .overlay { shape.strokeBorder(isPressed ? NTheme.accentText.opacity(0.7) : NTheme.line) }
            .scaleEffect(isPressed && !reduceMotion ? 0.92 : 1)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: size.radius, style: .continuous) }
}
