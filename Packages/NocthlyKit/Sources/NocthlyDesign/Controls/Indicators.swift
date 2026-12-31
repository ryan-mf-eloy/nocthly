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
            // Never smaller than the smallest text.
            .font(NTheme.Fonts.symbol(max(side * 0.38, NTextStyle.caption.size)))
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
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates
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
        dot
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

    /// With "Differentiate without color" on, each state has a shape too.
    @ViewBuilder private var dot: some View {
        if differentiates, let symbol = Self.symbol(of: color) {
            Image(systemName: symbol).font(NTheme.Fonts.symbol(8)).foregroundStyle(color).fixedSize()
        } else {
            Circle().fill(color)
        }
    }

    static func symbol(of color: Color) -> String? {
        switch color {
        case NTheme.warning: "triangle.fill"
        case NTheme.danger: "square.fill"
        default: nil
        }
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
            // Still, the light would rest where it leaves the text at its dimmest.
            if isActive, !reduceMotion {
                let position = isMoving ? 1.6 : -0.6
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
