import NocthlyCore
import SwiftUI

/// How hard a model thinks. It has exactly the levels the model accepts, with the names the maker gives them, and the
/// last one is an event: the line opens into a band with a drawing of its own for each maker and line of models.
public struct NEffortSlider: View {
    private let model: ModelInfo
    @Binding private var effort: ReasoningEffort?
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - model: without levels, nothing is drawn.
    ///   - effort: `nil` is the level the service uses by itself, which is where the knob then is.
    public init(model: ModelInfo, effort: Binding<ReasoningEffort?>) {
        self.model = model
        _effort = effort
    }

    public var body: some View {
        let level = level, choice = $effort
        if model.efforts.count > 1 {
            VStack(spacing: NTheme.Space.xs) {
                if isMaximum {
                    EffortBand(title: level.title, effect: EffortEffect(model.ref))
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))
                } else {
                    HStack {
                        Text(L("Esforço", "Effort")).nText(.body, NTheme.textSecondary)
                        Spacer(minLength: NTheme.Space.s)
                        Text(level.title).nText(.label).contentTransition(.numericText())
                    }
                    .transition(.opacity)
                }
                NStepSlider(
                    model.efforts.map { NOption($0, $0.title) },
                    selection: Binding(get: { level }, set: { choice.wrappedValue = $0 }), label: L("Esforço", "Effort")
                )
            }
            .nAnimation(.control, value: isMaximum)
            .nAnimation(.control, value: level)
            .sensoryFeedback(.levelChange, trigger: isMaximum) { _, isMaximum in isMaximum }
        }
    }

    private var level: ReasoningEffort { model.shownEffort(effort) }
    private var isMaximum: Bool { model.isMaximum(level) }
}

nonisolated extension ModelInfo {
    /// The level the slider shows for a choice that may be missing, or belong to another model.
    public func shownEffort(_ choice: ReasoningEffort?) -> ReasoningEffort {
        choice.flatMap { effort(closestTo: $0) } ?? defaultEffort ?? efforts.first ?? .medium
    }

    /// Whether a level is as far as the model goes. One level alone is no maximum.
    public func isMaximum(_ effort: ReasoningEffort) -> Bool { efforts.count > 1 && effort == efforts.last }
}
