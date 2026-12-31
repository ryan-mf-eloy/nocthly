import NocthlyCore
import SwiftUI

/// Position ↔ value for the slider.
nonisolated enum SliderMath {
    static func value(at fraction: Double, in range: ClosedRange<Double>, step: Double?) -> Double {
        let span = range.upperBound - range.lowerBound
        let raw = range.lowerBound + min(max(fraction, 0), 1) * span
        guard let step, step > 0 else { return raw }
        return range.lowerBound + min(((raw - range.lowerBound) / step).rounded(), steps(in: range, of: step)) * step
    }

    static func fraction(of value: Double, in range: ClosedRange<Double>) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    /// One arrow key or one VoiceOver adjustment.
    static func nudged(_ value: Double, by direction: Double, in range: ClosedRange<Double>, step: Double?) -> Double {
        let amount = step ?? (range.upperBound - range.lowerBound) / 20
        let highest = step.map { range.lowerBound + steps(in: range, of: $0) * $0 } ?? range.upperBound
        return min(max(value + direction * amount, range.lowerBound), highest)
    }

    /// Whole steps that fit in the range, forgiving rounding errors such as 0.3 / 0.1.
    private static func steps(in range: ClosedRange<Double>, of step: Double) -> Double {
        ((range.upperBound - range.lowerBound) / step + 1e-9).rounded(.down)
    }
}

/// A horizontal slider. The arrow keys move it when it has the focus.
public struct NSlider: View {
    @Binding private var value: Double
    private let range: ClosedRange<Double>
    private let step: Double?
    private let label: String
    private let format: (Double) -> String
    private let onEditingChanged: (@MainActor (Bool) -> Void)?
    @State private var isHovered = false
    @State private var isDragging = false
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nForcedState) private var forced

    private static let knob: CGFloat = 16

    /// - Parameters:
    ///   - label: what it adjusts, for VoiceOver.
    ///   - format: how VoiceOver reads the value; a percentage of the range by default.
    ///   - onEditingChanged: true when a drag starts, false when it ends.
    public init(
        value: Binding<Double>, in range: ClosedRange<Double> = 0...1, step: Double? = nil, label: String,
        format: ((Double) -> String)? = nil, onEditingChanged: (@MainActor (Bool) -> Void)? = nil
    ) {
        _value = value
        self.range = range
        self.step = step
        self.label = label
        self.format = format ?? { "\(Int((SliderMath.fraction(of: $0, in: range) * 100).rounded()))%" }
        self.onEditingChanged = onEditingChanged
    }

    public var body: some View {
        GeometryReader { proxy in
            let travel = max(proxy.size.width - Self.knob, 1)
            let position = SliderMath.fraction(of: value, in: range) * travel
            ZStack(alignment: .leading) {
                Capsule().fill(NTheme.textPrimary.opacity(0.15)).frame(height: 2)
                Capsule().fill(NTheme.textPrimary).frame(width: position + Self.knob / 2, height: 2)
                Circle()
                    .fill(.white)
                    .frame(width: Self.knob, height: Self.knob)
                    .scaleEffect(state.isPressed ? 1.15 : state.isHovered ? 1.08 : 1)
                    .focusRing(state.isFocused, in: Circle())
                    .offset(x: position)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            onEditingChanged?(true)
                        }
                        let new = SliderMath.value(at: (drag.location.x - Self.knob / 2) / travel, in: range, step: step)
                        if new != value { value = new }
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingChanged?(false)
                    }
            )
        }
        .frame(minWidth: 80)
        .frame(height: NTheme.minimumTarget)
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: state)
        // As one drawing, or the line shows through the knob.
        .compositingGroup()
        .opacity(isEnabled ? 1 : 0.4)
        .focusable(isEnabled, interactions: .activate)
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            nudge(press.key == .leftArrow ? -1 : 1)
            return .handled
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(format(value))
        .accessibilityAdjustableAction { nudge($0 == .increment ? 1 : -1) }
    }

    private var state: ControlState {
        forced ?? ControlState(isHovered: isHovered && isEnabled, isPressed: isDragging, isFocused: isFocused)
    }

    private func nudge(_ direction: Double) {
        value = SliderMath.nudged(value, by: direction, in: range, step: step)
    }
}
