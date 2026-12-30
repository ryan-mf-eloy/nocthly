import NocthlyCore
import SwiftUI

/// A turning arc. With reduced motion it breathes instead of turning.
public struct NSpinner: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isMoving = false
    private let size: CGFloat
    private let color: Color

    public init(size: CGFloat = 16, color: Color = NTheme.textPrimary) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        Circle()
            .trim(from: 0, to: 0.72)
            .stroke(color, style: StrokeStyle(lineWidth: max(size / 9, 1.5), lineCap: .round))
            .padding(max(size / 18, 0.75))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(isMoving && !reduceMotion ? 360 : 0))
            .opacity(isMoving && reduceMotion ? 0.4 : 1)
            .animation(
                reduceMotion
                    ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true)
                    : .linear(duration: 0.8).repeatForever(autoreverses: false),
                value: isMoving
            )
            .onAppear { isMoving = true }
            .accessibilityElement()
            .accessibilityLabel(L("Carregando", "Loading"))
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// A thin bar. Pass `nil` when the progress is unknown.
public struct NProgressBar: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isMoving = false
    private let value: Double?
    private let color: Color
    private let label: String

    /// - Parameters:
    ///   - value: 0 to 1, or `nil`.
    ///   - label: what is progressing, for VoiceOver.
    public init(value: Double?, color: Color = NTheme.accent, label: String) {
        self.value = value.map { min(max($0, 0), 1) }
        self.color = color
        self.label = label
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            Capsule().fill(NTheme.textPrimary.opacity(0.13)).overlay(alignment: .leading) {
                if let value {
                    Capsule().fill(color).frame(width: max(width * value, value > 0 ? 4 : 0))
                        .nAnimation(.control, value: value)
                } else {
                    Capsule().fill(color)
                        .frame(width: reduceMotion ? width : width * 0.3)
                        .offset(x: reduceMotion ? 0 : isMoving ? width : -width * 0.3)
                        .opacity(reduceMotion && isMoving ? 0.35 : 1)
                        .animation(
                            reduceMotion
                                ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true)
                                : .easeInOut(duration: 1.2).repeatForever(autoreverses: false),
                            value: isMoving
                        )
                        .onAppear { isMoving = true }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value.map { "\(Int(($0 * 100).rounded()))%" } ?? L("Em andamento", "In progress"))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// A small coloured label.
public struct NTag: View {
    private let text: String
    private let symbol: String?
    private let color: Color?

    /// - Parameter color: `nil` for a neutral grey tag.
    public init(_ text: String, symbol: String? = nil, color: Color? = nil) {
        self.text = text
        self.symbol = symbol
        self.color = color
    }

    public var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(text).lineLimit(1)
        }
        .font(NTheme.Fonts.captionStrong)
        .foregroundStyle(color ?? NTheme.textPrimary.opacity(0.8))
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background((color ?? NTheme.textPrimary).opacity(color == nil ? 0.1 : 0.16), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// A keyboard shortcut as key caps.
public struct NShortcutHint: View {
    private let keys: [String]

    /// - Parameter shortcut: symbols in a row, e.g. "⌃⌥N", or keys separated by spaces, e.g. "⌘ Return".
    public init(_ shortcut: String) {
        keys = Self.split(shortcut)
    }

    public var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(NTheme.Fonts.captionStrong)
                    .foregroundStyle(NTheme.textSecondary)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous).strokeBorder(NTheme.line)
                    }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(keys.map(Self.spokenName).joined(separator: " "))
    }

    nonisolated static func split(_ shortcut: String) -> [String] {
        let modifiers: Set<Character> = ["⌃", "⌥", "⇧", "⌘"]
        return shortcut.split(separator: " ").flatMap { part -> [String] in
            let leading = part.prefix { modifiers.contains($0) }
            let rest = part.dropFirst(leading.count)
            return leading.map(String.init) + (rest.isEmpty ? [] : [String(rest)])
        }
    }

    private static func spokenName(_ key: String) -> String {
        switch key {
        case "⌃": "Control"
        case "⌥": "Option"
        case "⇧": "Shift"
        case "⌘": L("Comando", "Command")
        default: key
        }
    }
}
