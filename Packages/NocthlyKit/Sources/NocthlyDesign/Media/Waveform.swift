import NocthlyCore
import SwiftUI

/// Any number of values that animate together.
nonisolated struct AnimatableLevels: VectorArithmetic, Hashable, Sendable {
    var values: [Double]

    static var zero: AnimatableLevels { AnimatableLevels(values: []) }

    static func + (lhs: Self, rhs: Self) -> Self { combine(lhs, rhs, +) }
    static func - (lhs: Self, rhs: Self) -> Self { combine(lhs, rhs, -) }
    mutating func scale(by factor: Double) { values = values.map { $0 * factor } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }

    /// `zero` has no values, so the shorter side counts as zeros.
    private static func combine(_ lhs: Self, _ rhs: Self, _ operation: (Double, Double) -> Double) -> Self {
        let count = max(lhs.values.count, rhs.values.count)
        return AnimatableLevels(values: (0..<count).map { index in
            operation(
                index < lhs.values.count ? lhs.values[index] : 0,
                index < rhs.values.count ? rhs.values[index] : 0
            )
        })
    }
}

/// Audio levels as rounded bars. It only moves when the levels change; there is no timer inside.
public struct Waveform: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    private let levels: [Double]
    private let color: Color
    private let barWidth: CGFloat
    private let spacing: CGFloat

    /// A history of levels, from 0 to 1, one bar each.
    public init(levels: [Float], color: Color = NTheme.textPrimary, barWidth: CGFloat = 3, spacing: CGFloat = 2) {
        self.levels = levels.map { min(max(Double($0), 0), 1) }
        self.color = color
        self.barWidth = barWidth
        self.spacing = spacing
    }

    /// One current level drawn as a small group of bars, taller in the middle. For the compact notch.
    public init(level: Float, bars: Int = 5, color: Color = NTheme.textPrimary, barWidth: CGFloat = 3, spacing: CGFloat = 2) {
        self.init(levels: Self.spread(level, over: bars), color: color, barWidth: barWidth, spacing: spacing)
    }

    public var body: some View {
        WaveformShape(levels: AnimatableLevels(values: levels), barWidth: barWidth)
            .fill(color)
            .frame(width: max(CGFloat(levels.count) * (barWidth + spacing) - spacing, 0))
            .frame(minHeight: barWidth)
            .animation(reduceMotion ? nil : .linear(duration: 0.1), value: levels)
            .accessibilityElement()
            .accessibilityLabel(L("Nível do áudio", "Audio level"))
            .accessibilityAddTraits(.updatesFrequently)
    }

    nonisolated static func spread(_ level: Float, over bars: Int) -> [Float] {
        guard bars > 1 else { return bars == 1 ? [level] : [] }
        // Uneven on purpose: a perfect bell looks like a logo, not like sound.
        let texture: [Float] = [1, 0.72, 0.9, 0.62, 0.84]
        return (0..<bars).map { index in
            let distance = abs(Float(index) / Float(bars - 1) * 2 - 1)
            return level * (1 - 0.55 * distance) * texture[index % texture.count]
        }
    }
}

private nonisolated struct WaveformShape: Shape {
    var levels: AnimatableLevels
    let barWidth: CGFloat

    var animatableData: AnimatableLevels {
        get { levels }
        set { levels = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let count = levels.values.count
        guard count > 0 else { return path }
        let stride = count > 1 ? (rect.width - barWidth) / CGFloat(count - 1) : 0
        for (index, level) in levels.values.enumerated() {
            let height = max(rect.height * min(max(level, 0), 1), barWidth)
            path.addRoundedRect(
                in: CGRect(x: rect.minX + CGFloat(index) * stride, y: rect.midY - height / 2, width: barWidth, height: height),
                cornerSize: CGSize(width: barWidth / 2, height: barWidth / 2)
            )
        }
        return path
    }
}
