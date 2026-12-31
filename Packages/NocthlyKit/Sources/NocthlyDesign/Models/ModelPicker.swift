import NocthlyCore
import SwiftUI

/// Which model answers, and how much it thinks: the companies as marks, the models of the one in use, and exactly the
/// levels its model has. For `nPopover`.
///
/// Every click counts at once. The first mark, the face, leaves the choice to Nocthly.
public struct NModelPicker: View {
    private let providers: [NModelProvider]
    @Binding private var selection: ModelRef?
    @Binding private var effort: ReasoningEffort?
    private let models: (BackendID) async -> [ModelInfo]
    private let onConnect: (BackendID) -> Void

    /// Whose models are in the list.
    @State private var shown: BackendID?
    @State private var loaded: [BackendID: [ModelInfo]] = [:]
    /// The last choice in each place, for whoever goes back and forth.
    @State private var last: [BackendID: ModelRef] = [:]
    /// `nil` until the person says: then they are open only when one of them is in use.
    @State private var showsPrevious: Bool?
    @State private var listHeight: CGFloat = 0
    @Namespace private var namespace

    /// As wide as five marks, or a name with a few words beside it.
    public static let width: CGFloat = 324
    private static let tallestList: CGFloat = 178

    /// - Parameters:
    ///   - providers: in the order to show them. Two ways to the same company become one mark.
    ///   - selection: `nil` leaves it to Nocthly.
    ///   - effort: of the model that is selected. `nil` is the level the service uses by itself.
    ///   - models: asked once for each provider while the picker is open.
    ///   - onConnect: a provider that is not ready was clicked.
    public init(
        providers: [NModelProvider], selection: Binding<ModelRef?>, effort: Binding<ReasoningEffort?>,
        models: @escaping (BackendID) async -> [ModelInfo], onConnect: @escaping (BackendID) -> Void
    ) {
        self.providers = providers
        _selection = selection
        _effort = effort
        self.models = models
        self.onConnect = onConnect
        _shown = State(initialValue: selection.wrappedValue?.backend)
    }

    public var body: some View {
        let maker = makers.first { $0.has(shown) }
        VStack(spacing: 0) {
            marks
            if let maker { way(to: maker).transition(.opacity) }
            if let shown {
                if isMissing {
                    connect(shown).padding(.top, NTheme.Space.s - 2).transition(.opacity)
                } else {
                    list(of: shown).padding(.top, NTheme.Space.s - 2)
                    if let model = current, model.efforts.count > 1 { level(of: model).transition(.opacity) }
                }
            }
        }
        .padding(NTheme.Space.s)
        .frame(width: Self.width)
        .nAnimation(.control, value: shown)
        .nAnimation(.control, value: selection)
        .nAnimation(.control, value: showsPrevious)
        .nAnimation(.control, value: loaded)
        .task(id: isMissing ? nil : shown) { await load() }
        .onChange(of: shown) {
            showsPrevious = nil
            choose()
        }
    }

    private var makers: [ModelMaker] { ModelMaker.makers(of: providers) }

    /// What is in use no longer answers.
    private var isMissing: Bool { providers.contains { $0.id == shown && !$0.isReady } }

    private var current: ModelInfo? {
        guard let shown, let selection else { return nil }
        return loaded[shown]?.first { $0.ref == selection }
    }

    // MARK: Companies

    private var marks: some View {
        HStack(spacing: 0) {
            MarkButton(title: L("Automático", "Automatic"), isSelected: shown == nil, namespace: namespace) {
                shown = nil
                selection = nil
            } mark: {
                NocthlyFace(isActive: false).frame(height: 17)
            }
            ForEach(makers) { maker in
                MarkButton(
                    title: maker.name, isReady: maker.isReady, isSelected: maker.has(shown), namespace: namespace
                ) {
                    if let way = maker.readyWays.first { if !maker.has(shown) { shown = way.id } } else { onConnect(maker.ways[0].id) }
                } mark: {
                    ServiceIcon(id: maker.mark, name: maker.name, size: 20)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Quem responde", "Who answers"))
    }

    /// Which of the two ways is in use: a choice when there are two to choose from, otherwise only its name.
    @ViewBuilder
    private func way(to maker: ModelMaker) -> some View {
        let open = maker.openWays(using: shown)
        if open.count > 1 {
            NSegmented(
                open.map { NOption($0.id, $0.id.usesSubscription ? L("Assinatura", "Subscription") : L("Chave de API", "API key")) },
                selection: $shown.orElse(maker.ways[0].id), label: maker.name, fillsWidth: true
            )
            .padding(.top, NTheme.Space.s)
        } else if maker.ways.count > 1, let way = open.first {
            Text(way.name)
                .nText(.caption, NTheme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.top, 10)
        }
    }

    // MARK: Models

    @ViewBuilder
    private func list(of backend: BackendID) -> some View {
        if let models = loaded[backend] {
            let previous = models.filter(\.isPrevious), isOpen = showsPrevious ?? previous.contains { $0.ref == selection }
            CutInARow(row: NTheme.Space.row, content: listHeight, limit: Self.tallestList) {
                NScroll(fade: 12) {
                    VStack(spacing: 0) {
                        ForEach(models.filter { !$0.isPrevious }) { row($0) }
                        if !previous.isEmpty {
                            PreviousButton(isOpen: isOpen) { showsPrevious = !isOpen }
                            if isOpen { ForEach(previous) { row($0) } }
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                }
            }
            .id(backend)
            .transition(.opacity)
        } else {
            Text(L("Lendo os modelos", "Reading the models"))
                .nText(.body, NTheme.textSecondary)
                .nShimmer()
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: NTheme.Space.row, alignment: .leading)
                .transition(.opacity)
        }
    }

    /// In place of the models, when nobody would answer with them.
    private func connect(_ backend: BackendID) -> some View {
        HStack(spacing: NTheme.Space.s) {
            Text(L("Não está conectado", "Not connected")).nText(.body, NTheme.warning).lineLimit(1)
            Spacer(minLength: 0)
            NButton(L("Conectar", "Connect"), kind: .primary, size: .small) { onConnect(backend) }
        }
        .padding(.leading, 10)
        .frame(minHeight: NTheme.Space.row)
    }

    private func row(_ model: ModelInfo) -> some View {
        ModelRow(model: model, isSelected: model.ref == selection) {
            selection = model.ref
            last[model.ref.backend] = model.ref
        }
    }

    // MARK: Level

    private func level(of model: ModelInfo) -> some View {
        VStack(spacing: 0) {
            NDivider().padding(.vertical, NTheme.Space.s)
            NEffortSlider(model: model, effort: $effort)
            AutomaticLevel(
                step: model.defaultEffort.flatMap { model.efforts.firstIndex(of: $0) }, count: model.efforts.count, isOn: effort == nil
            ) { effort = nil }
        }
        .padding(.horizontal, 10)
    }

    // MARK: Choosing

    private func load() async {
        guard let shown, !isMissing, loaded[shown] == nil else { return }
        let found = await models(shown)
        guard !Task.isCancelled else { return }
        loaded[shown] = found.isEmpty ? [ownDefault(of: shown)] : found
        choose()
    }

    /// Another place was opened: its last model, or its first, is in use from now on.
    private func choose() {
        guard let shown, selection?.backend != shown, let first = loaded[shown]?.first else { return }
        selection = last[shown] ?? first.ref
    }

    /// One that cannot list its models still answers with its own.
    private func ownDefault(of backend: BackendID) -> ModelInfo {
        ModelInfo(
            ref: ModelRef(backend: backend, model: ""), name: providers.first { $0.id == backend }?.name ?? backend.displayName,
            detail: L("modelo padrão", "default model")
        )
    }
}

private extension Binding where Value == BackendID? {
    /// For a control that always has a choice.
    func orElse(_ standard: BackendID) -> Binding<BackendID> { self[default: standard] }
    subscript(default standard: BackendID) -> Binding<BackendID> {
        Binding<BackendID>(get: { wrappedValue ?? standard }, set: { wrappedValue = $0 })
    }
}

private struct MarkButton<Mark: View>: View {
    let title: String
    var isReady = true
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: @MainActor () -> Void
    @ViewBuilder let mark: () -> Mark

    var body: some View {
        StatefulButton(action: action) {
            mark().accessibilityHidden(true)
        } surface: { mark, state in
            VStack(spacing: 5) {
                mark.frame(height: 20)
                // What a click does, where the name alone would not say it.
                Text(!isReady && state.isHovered ? L("Conectar", "Connect") : title)
                    .nText(.caption, isSelected ? NTheme.textPrimary : NTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .contentTransition(.opacity)
            }
            .opacity(isReady || state.isHovered ? 1 : 0.38)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background {
                if isSelected {
                    shape.fill(NTheme.surfaceActive).matchedGeometryEffect(id: "maker", in: namespace)
                } else {
                    shape.fill(NTheme.textPrimary.opacity(state.isPressed ? 0.1 : state.isHovered ? 0.06 : 0))
                }
            }
            .focusRing(state.isFocused, in: shape)
            .contentShape(shape)
            .nAnimation(.press, value: state)
        }
        .accessibilityLabel(title)
        .accessibilityValue(isReady ? "" : L("não conectado", "not connected"))
        .accessibilityHint(isReady ? "" : L("Abre os ajustes para conectar", "Opens the settings to connect it"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }
}

private struct ModelRow: View {
    let model: ModelInfo
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        StatefulButton(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                Text(model.ref.model.isEmpty ? model.name : model.shortName).nText(.label, NTheme.textPrimary)
                if let detail = model.detail { Text(detail).nText(.caption, NTheme.textSecondary) }
                Spacer(minLength: 0)
                if isSelected { NCheckmark(size: 13, color: NTheme.textPrimary) }
            }
            .lineLimit(1)
        } surface: { label, state in
            label
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: NTheme.Space.row)
                .background(NTheme.textPrimary.opacity(isSelected ? 0.08 : state.isHovered ? 0.05 : 0), in: shape)
                .opacity(state.isPressed ? 0.7 : 1)
                .focusRing(state.isFocused, in: shape)
                .contentShape(Rectangle())
                .nAnimation(.press, value: state)
        }
        .accessibilityLabel([model.name, model.detail].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }
}

/// Folds the generations that came before.
private struct PreviousButton: View {
    let isOpen: Bool
    let action: @MainActor () -> Void

    var body: some View {
        StatefulButton(action: action) {
            HStack(spacing: 6) {
                Text(L("Anteriores", "Previous"))
                Image(systemName: "chevron.right").font(NTheme.Fonts.symbol(8.5, weight: .semibold)).rotationEffect(.degrees(isOpen ? 90 : 0))
                Spacer(minLength: 0)
            }
            .nText(.caption)
        } surface: { label, state in
            label
                .foregroundStyle(state.isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .padding(.horizontal, 10)
                .frame(minHeight: NTheme.minimumTarget)
                .focusRing(state.isFocused, in: Capsule())
                .contentShape(Rectangle())
        }
        .accessibilityLabel(L("Modelos anteriores", "Previous models"))
        .accessibilityValue(isOpen ? L("abertos", "shown") : L("fechados", "hidden"))
    }
}

/// Below the line of levels, at the one the service uses by itself. It is lit while the choice is left to the service,
/// and otherwise it is the way back.
private struct AutomaticLevel: View {
    /// `nil` when the service does not tell.
    let step: Int?
    let count: Int
    let isOn: Bool
    let action: @MainActor () -> Void

    var body: some View {
        BelowStep(step: step ?? 0, count: count) {
            Image(systemName: "arrowtriangle.up.fill")
                .font(NTheme.Fonts.symbol(5))
                .foregroundStyle(isOn ? NTheme.textPrimary : NTheme.textTertiary)
                .opacity(step == nil ? 0 : 1)
                .accessibilityHidden(true)
            StatefulButton(action: action) {
                Text(L("Automático", "Automatic")).nText(isOn ? .captionStrong : .caption)
            } surface: { label, state in
                label
                    .foregroundStyle(isOn || state.isHovered ? NTheme.textPrimary : NTheme.textTertiary)
                    .padding(.horizontal, NTheme.Space.xs)
                    .frame(height: NTheme.minimumTarget)
                    .focusRing(state.isFocused, in: Capsule())
                    .contentShape(Rectangle())
                    .nAnimation(.press, value: state)
            }
            .accessibilityLabel(L("Esforço automático", "Automatic effort"))
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
        .frame(height: NTheme.minimumTarget)
        .nAnimation(.control, value: isOn)
    }
}

/// As tall as its content when there is room. Otherwise it ends inside a row, so that nobody takes the last one in sight
/// for the last one there is, and below its name, which the soft edge of the list would hide.
nonisolated struct CutInARow: Layout {
    let row: CGFloat
    let content: CGFloat
    let limit: CGFloat

    func height(in room: CGFloat?) -> CGFloat {
        let full = max(content, row), room = min(room ?? .infinity, limit)
        guard full > room else { return full }
        let part = row * 2 / 3
        return max(((room - part) / row).rounded(.down) * row + part, row)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let height = height(in: proposal.height)
        return CGSize(width: subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: height)).width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

/// Puts a mark exactly below a level of `NStepSlider`, and the words as close to it as the width allows.
private nonisolated struct BelowStep: Layout {
    let step: Int
    let count: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 200, height: 28))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        guard let mark = subviews.first, let words = subviews.last else { return }
        let x = StepMath.position(of: step, count: count, travel: max(bounds.width - StepMath.knob, 1)) + StepMath.knob / 2
        let width = words.sizeThatFits(.unspecified).width
        mark.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY), anchor: .top, proposal: .unspecified)
        words.place(
            at: CGPoint(x: bounds.minX + min(max(x - width / 2, 0), max(bounds.width - width, 0)), y: bounds.minY + 1), anchor: .topLeading,
            proposal: .unspecified
        )
    }
}
