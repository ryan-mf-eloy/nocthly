import NocthlyCore
import SwiftUI

/// The model in use, in a line: mark, name and level. It opens an `NModelPicker`.
///
/// While the model thinks as hard as it can, the drawing of `NEffortSlider` goes on in the chip, small and quiet.
public struct NModelChip: View {
    private let model: ModelInfo?
    private let effort: ReasoningEffort?
    private let isOpen: Bool
    private let action: () -> Void

    /// - Parameters:
    ///   - model: `nil` when Nocthly chooses.
    ///   - effort: the level that was saved for it, if any.
    public init(model: ModelInfo?, effort: ReasoningEffort?, isOpen: Bool, action: @escaping () -> Void) {
        self.model = model
        self.effort = effort
        self.isOpen = isOpen
        self.action = action
    }

    public var body: some View {
        StatefulButton { action() } label: {
            HStack(spacing: 6) {
                mark
                Text(name).nText(.label).lineLimit(1).contentTransition(.opacity)
                if let level {
                    Text(level)
                        .nText(.body, isMaximum ? NTheme.textPrimary.opacity(0.8) : NTheme.textTertiary)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
            }
        } surface: { label, state in
            label
                .foregroundStyle(isOpen || isMaximum || state.isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: NTheme.minimumTarget)
                .background {
                    if isMaximum, let model { EffortTrace(effect: EffortEffect(model.ref)).transition(.opacity) }
                }
                .background(NTheme.textPrimary.opacity(isOpen ? 0.12 : state.isHovered ? 0.08 : 0), in: Capsule())
                .focusRing(state.isFocused, in: Capsule())
                .contentShape(Capsule())
                .opacity(state.isPressed ? 0.7 : 1)
                .nAnimation(.press, value: state)
        }
        .nAnimation(.control, value: name)
        .nAnimation(.control, value: effort)
        .accessibilityLabel(L("Modelo", "Model"))
        .accessibilityValue([model?.name ?? name, model?.ref.backend.displayName, level].compactMap(\.self).joined(separator: ", "))
        .accessibilityHint(L("Escolhe quem responde e com que esforço", "Chooses who answers and with how much effort"))
    }

    private var name: String { model?.shortName ?? L("Automático", "Automatic") }

    private var level: String? {
        guard let model, model.efforts.count > 1 else { return nil }
        return effort == nil ? "Auto" : model.shownEffort(effort).title
    }

    private var isMaximum: Bool {
        guard let model, effort != nil else { return false }
        return model.isMaximum(model.shownEffort(effort))
    }

    @ViewBuilder private var mark: some View {
        if let model {
            ServiceIcon(id: model.ref.backend.makerMark, name: model.ref.backend.makerName, size: 14)
        } else {
            NocthlyFace(isActive: false).frame(height: 11)
        }
    }
}

/// The drawing of a maximum, small. It is only there while the panel is open and the level is the last one.
struct EffortTrace: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var start = Date.now
    let effect: EffortEffect

    /// Half the pace of the band of the slider: this one stays for as long as the person writes.
    static let interval: TimeInterval = 1 / 16

    var body: some View {
        TimelineView(.animation(minimumInterval: Self.interval, paused: reduceMotion)) { context in
            // Starts from the moment that stays without motion, in which the drawing is whole.
            let time = 4 + (reduceMotion ? 0 : context.date.timeIntervalSince(start))
            Canvas { graphics, size in
                if effect.pattern == .glow { graphics.addFilter(.blur(radius: 8)) }
                for mark in effect.trace(in: size, at: time) {
                    graphics.fill(mark.isRound ? Path(ellipseIn: mark.frame) : Path(mark.frame), with: .color(mark.color.color))
                }
            }
        }
        .background { LinearGradient(colors: effect.colors.prefix(2).map(\.color), startPoint: .leading, endPoint: .trailing) }
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

nonisolated extension EffortEffect {
    struct Mark: Equatable {
        var frame: CGRect
        var isRound: Bool
        var color: NColorValue
    }

    /// The same drawing in the space of a chip, quiet enough for the words over it.
    func trace(in size: CGSize, at time: TimeInterval) -> [Mark] {
        let light = colors.count > 2 ? colors[2] : NColorValue(white: 1)
        guard size.width > 0, size.height > 0 else { return [] }
        if pattern == .glow {
            return (0..<2).map { index in
                let phase = time * (0.8 + 0.3 * Double(index)) + Double(index) * 2.4
                let place = CGPoint(x: size.width * (0.86 - 0.2 * Double(index) + 0.1 * sin(phase)), y: size.height * (0.5 + 0.3 * cos(phase * 1.3)))
                let color = index == 0 ? light : colors[1].mixed(with: NColorValue(white: 1), by: 0.2)
                return Mark(
                    frame: CGRect(x: place.x - 22, y: place.y - 12, width: 44, height: 24), isRound: true, color: color.withOpacity(0.7)
                )
            }
        }
        let step: CGFloat = 4, center = CGPoint(x: size.width - 14, y: size.height / 2)
        var marks: [Mark] = []
        for column in 0...Int(size.width / step) {
            for row in 0...Int(size.height / step) {
                let place = CGPoint(x: (CGFloat(column) + 0.5) * step, y: (CGFloat(row) + 0.5) * step)
                let x = place.x / size.width
                var value = pattern == .mosaic
                    ? min(max((x - 0.4) * 1.5, 0), 1) * Self.beat(column, row, time: time)
                    : Self.light(pattern, x: x, point: CGPoint(x: place.x - center.x, y: place.y - center.y), time: time)
                if pattern == .moon, value < 0.05 { value = max(value, Self.star(column, row, x: x, time: time)) }
                guard value > 0.05 else { continue }
                let side = pattern == .mosaic ? step - 0.6 : (step - 0.6) * value
                marks.append(Mark(
                    frame: CGRect(x: place.x - side / 2, y: place.y - side / 2, width: side, height: side),
                    isRound: pattern != .mosaic, color: light.withOpacity(0.45 * value)
                ))
            }
        }
        return marks
    }
}
