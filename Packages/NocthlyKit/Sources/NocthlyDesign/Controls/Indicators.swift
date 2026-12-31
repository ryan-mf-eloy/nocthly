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
            .trim(from: 0, to: 0.28)
            .stroke(color, style: StrokeStyle(lineWidth: max(size / 10, 1.5), lineCap: .round))
            .background { Circle().stroke(color.opacity(0.18), lineWidth: max(size / 10, 1.5)) }
            .padding(max(size / 20, 0.75))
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
    public init(value: Double?, color: Color = NTheme.textPrimary, label: String) {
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
        .frame(height: 2)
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
            if let symbol { Image(systemName: symbol).font(NTheme.Fonts.symbol(10.5)) }
            Text(text).lineLimit(1)
        }
        .nText(.captionStrong, color ?? NTheme.textPrimary.opacity(0.8))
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
                    .nText(.caption, NTheme.textSecondary)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(keys.map(KeyName.spoken).joined(separator: " "))
    }

    nonisolated static func split(_ shortcut: String) -> [String] {
        let modifiers: Set<Character> = ["⌃", "⌥", "⇧", "⌘"]
        return shortcut.split(separator: " ").flatMap { part -> [String] in
            let leading = part.prefix { modifiers.contains($0) }
            let rest = part.dropFirst(leading.count)
            return leading.map(String.init) + (rest.isEmpty ? [] : [String(rest)])
        }
    }

}

enum KeyName {
    static func spoken(_ key: String) -> String {
        switch key {
        case "⌃": "Control"
        case "⌥": "Option"
        case "⇧": "Shift"
        case "⌘": L("Comando", "Command")
        default: key
        }
    }
}

/// Keys as large as the real ones, that go down when the person presses them.
public struct NKeycaps: View {
    private let keys: [String]
    private let pressed: Set<String>
    private let side: CGFloat

    /// - Parameters:
    ///   - shortcut: as in `NShortcutHint`.
    ///   - pressed: the keys being held now, by the same names.
    public init(_ shortcut: String, pressed: Set<String> = [], side: CGFloat = 58) {
        keys = NShortcutHint.split(shortcut)
        self.pressed = pressed
        self.side = side
    }

    public var body: some View {
        HStack(spacing: side * 0.17) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in cap(key, isPressed: pressed.contains(key)) }
        }
        .accessibilityElement()
        .accessibilityLabel(keys.map(KeyName.spoken).joined(separator: " "))
    }

    private func cap(_ key: String, isPressed: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
        return Text(key)
            .font(NTheme.Fonts.symbol(side * 0.38))
            .foregroundStyle(isPressed ? NTheme.textOnLight : NTheme.textPrimary)
            .padding(.horizontal, side * 0.2)
            .frame(minWidth: side, minHeight: side)
            .background(isPressed ? NTheme.textPrimary : NTheme.surfaceRaised, in: shape)
            .overlay { shape.strokeBorder(NTheme.line, lineWidth: NTheme.hairline) }
            // The body of the key, which disappears as it goes down.
            .background { shape.fill(NTheme.textPrimary.opacity(isPressed ? 0.6 : 0.16)).offset(y: isPressed ? 0 : 3) }
            .offset(y: isPressed ? 3 : 0)
            .nAnimation(.press, value: isPressed)
    }
}

/// A tick that draws itself when it appears.
public struct NCheckmark: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isDrawn = false
    private let size: CGFloat
    private let color: Color

    public init(size: CGFloat = 14, color: Color = NTheme.success) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        TickShape()
            .trim(from: 0, to: isDrawn || reduceMotion ? 1 : 0)
            .stroke(color, style: StrokeStyle(lineWidth: max(size * 0.12, 1.5), lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .onAppear {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.32).delay(0.05)) { isDrawn = true }
            }
            .accessibilityElement()
            .accessibilityLabel(L("Pronto", "Done"))
    }
}

private struct TickShape: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.16, y: rect.minY + rect.height * 0.54))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.4, y: rect.minY + rect.height * 0.77))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.86, y: rect.minY + rect.height * 0.25))
        return path
    }
}

/// A state as a small dot. While something is live a ring leaves it, once in a while.
public struct NStatusDot: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isPulsing = false
    private let color: Color
    private let isLive: Bool
    private let label: String

    /// - Parameter label: the state in words, for VoiceOver. A colour alone tells nothing.
    public init(_ color: Color = NTheme.success, isLive: Bool = false, label: String) {
        self.color = color
        self.isLive = isLive
        self.label = label
    }

    public var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .background {
                if isLive, !reduceMotion {
                    Circle().stroke(color, lineWidth: 1).scaleEffect(isPulsing ? 2.6 : 1).opacity(isPulsing ? 0 : 0.7)
                        .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: isPulsing)
                        .onAppear { isPulsing = true }
                }
            }
            .accessibilityElement()
            .accessibilityLabel(label)
    }
}

/// Where a short sequence is: one bar among dots.
public struct NStepDots: View {
    private let count: Int
    private let current: Int

    public init(count: Int, current: Int) {
        self.count = count
        self.current = current
    }

    public var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { step in
                Capsule()
                    .fill(NTheme.textPrimary.opacity(step == current ? 1 : 0.28))
                    .frame(width: step == current ? 18 : 4, height: 4)
            }
        }
        .nAnimation(.page, value: current)
        .accessibilityElement()
        .accessibilityLabel(L("Passo \(current + 1) de \(count)", "Step \(current + 1) of \(count)"))
    }
}

extension View {
    /// A light that crosses text or a shape while its content is on the way.
    public func nShimmer(_ isActive: Bool = true) -> some View {
        modifier(Shimmer(isActive: isActive))
    }
}

private struct Shimmer: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isMoving = false
    let isActive: Bool

    func body(content: Content) -> some View {
        content.mask {
            if isActive {
                let position = isMoving && !reduceMotion ? 1.6 : -0.6
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.4), location: 0), .init(color: .black, location: 0.5),
                        .init(color: .black.opacity(0.4), location: 1),
                    ],
                    startPoint: UnitPoint(x: position - 0.5, y: 0.4), endPoint: UnitPoint(x: position + 0.5, y: 0.6)
                )
                .animation(.linear(duration: 1.5).repeatForever(autoreverses: false), value: isMoving)
                .onAppear { isMoving = true }
                .onDisappear { isMoving = false }
            } else {
                Color.black
            }
        }
    }
}
