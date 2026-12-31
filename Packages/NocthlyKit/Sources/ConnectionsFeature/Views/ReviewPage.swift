import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The last stop before something runs on this Mac: what it does in plain words, and all of it as it was written.
struct ReviewPage: View {
    @Bindable var model: ConnectionsModel
    let review: ServerReview

    var body: some View {
        VStack(spacing: 0) {
            NScroll {
                VStack(alignment: .leading, spacing: NTheme.Space.l) {
                    Text(title).nText(.heading, NTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(review.items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { NDivider() }
                        ReviewItem(model: model, item: item, index: index, isOnly: review.items.count == 1)
                    }
                    ForEach(Array(review.problems.enumerated()), id: \.offset) { Caution(revealed($0.element)) }
                    if let failure = model.failure { Caution(failure) }
                }
                .padding(.horizontal, NTheme.Space.inset)
                .padding(.top, NTheme.Space.m)
                .padding(.bottom, NTheme.Space.m)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    model.notch.fitPanel(height: height + PanelFit.header(model.notch) + Self.footer)
                }
            }
            HStack(spacing: NTheme.Space.s) {
                Spacer(minLength: 0)
                NButton(L("Agora não", "Not now")) { model.goBack() }
                NButton(confirm, kind: .primary, isLoading: model.isSaving) { model.confirmReview() }.disabled(!review.isComplete)
            }
            .padding(.horizontal, NTheme.Space.inset)
            .frame(height: Self.footer, alignment: .top)
        }
        // Return alone does not accept it.
        .takesKeys()
    }

    static let footer: CGFloat = 52

    private var runs: Bool { review.items.contains { $0.isChosen && $0.runs } }

    private var title: String {
        if review.items.count > 1 { return L("Adicionar estes servidores?", "Add these servers?") }
        let name = review.items.first.map { revealed($0.connection.config.name) } ?? ""
        return runs ? L("Rodar \(name) neste Mac?", "Run \(name) on this Mac?") : L("Adicionar \(name)?", "Add \(name)?")
    }

    private var confirm: String {
        if review.items.count > 1 {
            let count = review.items.count { $0.isChosen }
            return count == review.items.count ? L("Adicionar todos", "Add all") : L("Adicionar \(count)", "Add \(count)")
        }
        return runs ? L("Rodar e conectar", "Run and connect") : L("Conectar", "Connect")
    }
}

private struct ReviewItem: View {
    @Bindable var model: ConnectionsModel
    let item: ServerReview.Item
    let index: Int
    let isOnly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            if !isOnly { heading }
            VStack(alignment: .leading, spacing: NTheme.Space.m) {
                if item.runs {
                    Text(CommandWords.explain(transport)).nText(.body, NTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    ExactText(transport.commandLine ?? "")
                } else {
                    Text(ConnectionWords.destination(transport)).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
                }
                if let warning = ConnectionWords.warning(transport) { Caution(warning) }
                if item.isChosen { values }
            }
            .padding(.leading, isOnly ? 0 : 20 + NTheme.Space.m)
        }
        .opacity(item.isChosen ? 1 : 0.5)
        .nAnimation(.control, value: item.isChosen)
    }

    private var transport: ConnectionTransport { item.connection.config.transport }

    private var heading: some View {
        PlainRow {
            model.review?.toggle(item.id)
        } label: {
            HStack(spacing: NTheme.Space.m) {
                Image(systemName: item.isChosen ? "checkmark.circle.fill" : "circle").font(NTheme.Fonts.symbol(16))
                    .foregroundStyle(item.isChosen ? NTheme.textPrimary : NTheme.textTertiary)
                    .contentTransition(.symbolEffect(.replace)).frame(width: 20)
                ConnectionLogo(model: model, config: item.connection.config, size: 18)
                Text(revealed(item.connection.config.name)).nText(.label, NTheme.textPrimary).lineLimit(1)
                if item.isKnown { Text(L("já conectado", "already connected")).nText(.caption, NTheme.textSecondary) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(item.isChosen ? [.isButton, .isSelected] : .isButton)
        } controls: { _ in EmptyView() }
    }

    @ViewBuilder
    private var values: some View {
        if model.review?.items.indices.contains(index) == true {
            ForEach(Array(item.variables.enumerated()), id: \.element.id) { position, variable in
                VariableRow(name: variable.name, value: $model[reviewValue: item.id, at: position], isGiven: !variable.value.isEmpty)
            }
            if item.asksForKey {
                NSecureField(L("Cole a chave", "Paste the key"), text: $model[reviewKey: item.id], label: L("Chave", "Key"))
            }
        }
    }
}

/// A variable the program gets. What came with the text is covered until the person asks to see it.
private struct VariableRow: View {
    let name: String
    @Binding var value: String
    @State private var wasGiven: Bool
    @State private var isShown = false

    init(name: String, value: Binding<String>, isGiven: Bool) {
        self.name = name
        _value = value
        _wasGiven = State(initialValue: isGiven)
    }

    var body: some View {
        if wasGiven {
            HStack(spacing: NTheme.Space.s) {
                Text(revealed(name)).nText(.code, NTheme.textSecondary)
                Text(isShown ? revealed(value) : "••••••").nText(.code, NTheme.textPrimary).lineLimit(isShown ? 4 : 1)
                    .contentTransition(.opacity)
                if !isSaved {
                    NIconButton(isShown ? "eye.slash" : "eye", label: isShown ? L("Esconder", "Hide") : L("Mostrar", "Show")) { isShown.toggle() }
                }
                Spacer(minLength: 0)
            }
            .nAnimation(.control, value: isShown)
        } else {
            NSecureField(L("Cole o valor", "Paste the value"), text: $value, label: revealed(name))
        }
    }

    /// What is in the keychain is not given to the screens.
    private var isSaved: Bool { value.allSatisfy { $0 == "•" } }
}
