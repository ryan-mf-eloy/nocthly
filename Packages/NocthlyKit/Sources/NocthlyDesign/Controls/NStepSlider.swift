import NocthlyCore
import SwiftUI

/// A few levels in a row, from less to more. Click a level, drag the knob or use the arrow keys.
public struct NStepSlider<Value: Hashable>: View {
    private let options: [NOption<Value>]
    @Binding private var selection: Value
    private let label: String
    @State private var isHovered = false
    @State private var isDragging = false
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nForcedState) private var forced

    /// - Parameter label: what is being chosen, for VoiceOver.
    public init(_ options: [NOption<Value>], selection: Binding<Value>, label: String) {
        self.options = options
        _selection = selection
        self.label = label
    }

    public var body: some View {
        GeometryReader { proxy in
            let travel = max(proxy.size.width - StepMath.knob, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(NTheme.textPrimary.opacity(0.15)).frame(height: 2)
                Capsule().fill(NTheme.textPrimary)
                    .frame(width: StepMath.position(of: index, count: options.count, travel: travel) + StepMath.knob / 2, height: 2)
                ForEach(options.indices, id: \.self) { step in
                    Circle()
                        .fill(step <= index ? NTheme.textPrimary : NTheme.surfaceStep)
                        .frame(width: 6, height: 6)
                        .offset(x: StepMath.position(of: step, count: options.count, travel: travel) + (StepMath.knob - 6) / 2)
                }
                Circle()
                    .fill(NTheme.textPrimary)
                    .frame(width: StepMath.knob, height: StepMath.knob)
                    .scaleEffect(state.isPressed ? 1.15 : state.isHovered ? 1.08 : 1)
                    .focusRing(state.isFocused, in: Circle())
                    .offset(x: StepMath.position(of: index, count: options.count, travel: travel))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        select(StepMath.step(at: drag.location.x, count: options.count, travel: travel))
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        .frame(minWidth: 100)
        .frame(height: NTheme.minimumTarget)
        .onHover { isHovered = $0 }
        .nAnimation(.control, value: index)
        .nAnimation(.press, value: state)
        .sensoryFeedback(.alignment, trigger: index)
        // As one drawing, or the line shows through the knob.
        .compositingGroup()
        .opacity(isEnabled ? 1 : 0.38)
        .focusable(isEnabled, interactions: .activate)
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            select(index + (press.key == .leftArrow ? -1 : 1))
            return .handled
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(options.indices.contains(index) ? options[index].title : "")
        .accessibilityAdjustableAction { select(index + ($0 == .increment ? 1 : -1)) }
    }

    private var index: Int { options.firstIndex { $0.value == selection } ?? 0 }

    private var state: ControlState {
        forced ?? ControlState(isHovered: isHovered && isEnabled, isPressed: isDragging, isFocused: isFocused)
    }

    private func select(_ step: Int) {
        guard options.indices.contains(step), options[step].isEnabled, options[step].value != selection else { return }
        selection = options[step].value
    }
}

/// Where each level is on the line.
nonisolated enum StepMath {
    static let knob: CGFloat = 16

    static func position(of step: Int, count: Int, travel: CGFloat) -> CGFloat {
        count > 1 ? travel * CGFloat(step) / CGFloat(count - 1) : 0
    }

    static func step(at x: CGFloat, count: Int, travel: CGFloat) -> Int {
        guard count > 1, travel > 0 else { return 0 }
        let fraction = min(max((x - knob / 2) / travel, 0), 1)
        return Int((fraction * CGFloat(count - 1)).rounded())
    }
}
