import NocthlyCore
import SwiftUI

/// The model in use, in a line: mark, name and level. It opens an `NModelPicker`.
///
/// While the model thinks as hard as it can, the chip keeps a still trace of the drawing of `NEffortSlider`.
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
            ServiceIcon(id: model.ref.backend.rawValue, name: model.ref.backend.displayName, size: 14)
        } else {
            NocthlyFace(isActive: false).frame(height: 11)
        }
    }
}

/// The drawing of a maximum, small and still.
struct EffortTrace: View {
    let effect: EffortEffect

    var body: some View {
        Canvas { graphics, size in draw(in: &graphics, size: size) }
            .background { LinearGradient(colors: effect.colors.prefix(2).map(\.color), startPoint: .leading, endPoint: .trailing) }
            .clipShape(Capsule())
            .accessibilityHidden(true)
    }

    private func draw(in graphics: inout GraphicsContext, size: CGSize) {
        let light = effect.colors.count > 2 ? effect.colors[2] : NColorValue(white: 1)
        if effect.pattern == .glow {
            graphics.addFilter(.blur(radius: 8))
            graphics.fill(
                Path(ellipseIn: CGRect(x: size.width - 38, y: 2, width: 44, height: size.height - 4)), with: .color(light.withOpacity(0.7).color)
            )
            return
        }
        let step: CGFloat = 4
        let center = CGPoint(x: size.width - 14, y: size.height / 2)
        for column in 0...Int(size.width / step) {
            for row in 0...Int(size.height / step) {
                let place = CGPoint(x: (CGFloat(column) + 0.5) * step, y: (CGFloat(row) + 0.5) * step)
                let x = place.x / size.width
                let value = effect.pattern == .mosaic
                    ? max((x - 0.4) * 1.5, 0) * EffortEffect.chance(column, row)
                    : EffortEffect.light(effect.pattern, x: x, point: CGPoint(x: place.x - center.x, y: place.y - center.y), time: 4)
                guard value > 0.05 else { continue }
                let side = effect.pattern == .mosaic ? step - 0.6 : (step - 0.6) * value
                let cell = CGRect(x: place.x - side / 2, y: place.y - side / 2, width: side, height: side)
                // Quiet enough for the words over it.
                graphics.fill(effect.pattern == .mosaic ? Path(cell) : Path(ellipseIn: cell), with: .color(light.withOpacity(0.45 * value).color))
            }
        }
    }
}
