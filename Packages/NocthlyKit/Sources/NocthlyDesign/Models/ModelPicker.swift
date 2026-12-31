import NocthlyCore
import SwiftUI

/// A way to reach models, as `NModelPicker` needs it.
public nonisolated struct NModelProvider: Identifiable, Hashable, Sendable {
    public var id: BackendID
    public var name: String
    /// It answers now: it has a key, or the person is signed in.
    public var isReady: Bool

    public init(id: BackendID, name: String, isReady: Bool) {
        self.id = id
        self.name = name
        self.isReady = isReady
    }
}

/// The model in use, in a line: mark, name and level. It opens an `NModelPicker`.
public struct NModelChip: View {
    private let model: ModelInfo?
    private let effort: ReasoningEffort?
    private let isOpen: Bool
    private let action: () -> Void

    /// - Parameter model: `nil` when Nocthly chooses.
    public init(model: ModelInfo?, effort: ReasoningEffort?, isOpen: Bool, action: @escaping () -> Void) {
        self.model = model
        self.effort = effort
        self.isOpen = isOpen
        self.action = action
    }

    public var body: some View {
        StatefulButton { action() } label: {
            HStack(spacing: 6) {
                if let model {
                    ServiceIcon(id: model.ref.backend.rawValue, name: model.ref.backend.displayName, size: 14)
                }
                Text(model?.name ?? L("Automático", "Automatic")).nText(.label).lineLimit(1)
                if let level { Text(level).nText(.body, NTheme.textTertiary).lineLimit(1) }
            }
        } surface: { label, state in
            label
                .padding(.horizontal, 10)
                .frame(height: NTheme.minimumTarget)
                .background(NTheme.textPrimary.opacity(isOpen ? 0.12 : state.isHovered ? 0.08 : 0), in: Capsule())
                .focusRing(state.isFocused, in: Capsule())
                .contentShape(Capsule())
                .opacity(state.isPressed ? 0.7 : 1)
        }
        .accessibilityLabel(L("Modelo", "Model"))
        .accessibilityValue([model?.name ?? L("Automático", "Automatic"), level].compactMap(\.self).joined(separator: ", "))
    }

    private var level: String? {
        guard let model, model.efforts.count > 1, let effort else { return nil }
        return model.shownEffort(effort).title
    }
}

/// Which model answers, and how much it thinks. For `nPopover`.
public struct NModelPicker: View {
    private let providers: [NModelProvider]
    @Binding private var selection: ModelRef?
    @Binding private var effort: ReasoningEffort?
    private let models: (BackendID) async -> [ModelInfo]
    private let onConnect: (BackendID) -> Void
    @State private var loaded: [BackendID: [ModelInfo]] = [:]

    public init(
        providers: [NModelProvider], selection: Binding<ModelRef?>, effort: Binding<ReasoningEffort?>,
        models: @escaping (BackendID) async -> [ModelInfo], onConnect: @escaping (BackendID) -> Void
    ) {
        self.providers = providers
        _selection = selection
        _effort = effort
        self.models = models
        self.onConnect = onConnect
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NScroll(fade: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    NRow(L("Automático", "Automatic"), isSelected: selection == nil) { selection = nil }
                    ForEach(providers) { group($0) }
                }
                .padding(.horizontal, NRowMetrics.bleed)
            }
            .frame(height: 250)
            if let model = loaded.values.joined().first(where: { $0.ref == selection }), model.efforts.count > 1 {
                NDivider().padding(.vertical, NTheme.Space.s)
                NEffortSlider(model: model, effort: $effort).padding(.horizontal, NRowMetrics.bleed)
            }
        }
        .padding(.vertical, NTheme.Space.s)
        .frame(width: 300)
        .task {
            for provider in providers where provider.isReady { loaded[provider.id] = await models(provider.id) }
        }
    }

    @ViewBuilder
    private func group(_ provider: NModelProvider) -> some View {
        if provider.isReady {
            NSectionHeader(provider.name).padding(.top, NTheme.Space.s)
            ForEach(loaded[provider.id] ?? []) { model in
                NRow(model.name, isSelected: model.ref == selection) { selection = model.ref }
            }
        } else {
            NRow(provider.name) { onConnect(provider.id) } trailing: { Text(L("Conectar", "Connect")) }
        }
    }
}
