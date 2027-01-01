import NocthlyCore
import NocthlyDesign
import SwiftUI
import UniformTypeIdentifiers

/// The guide of a service that needs something from the person: a page of the service to open, and then one field.
struct SetupPage: View {
    let model: ConnectionsModel
    @Bindable var setup: SetupModel

    var body: some View {
        VStack(spacing: NTheme.Space.l) {
            ServiceIcon(id: setup.form.entry.id, name: setup.form.entry.name, size: 44)
                .padding(.top, NTheme.Space.l)
            NPages(page, depth: page.depth) { page in
                switch page {
                case .vaults: if let vaults = setup.vaults { VaultList(model: model, setup: setup, picker: vaults) }
                case .step where setup.steps.isEmpty: SignInView(setup: setup)
                case .step(let step): SetupStepView(model: model, setup: setup, step: step)
                case .attempt: AttemptView(model: model, setup: setup)
                }
            }
            // Tall enough for any of its pages, so the panel stays still from one to the next.
            .frame(minHeight: 118, alignment: .top)
            NStepDots(count: setup.steps.count, current: setup.step).opacity(setup.hasGuide && setup.lender == nil && page != .vaults ? 1 : 0)
        }
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.bottom, NTheme.Space.xl)
        .frame(maxWidth: .infinity)
        .fitsPanel(model.notch)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottomLeading) { ways.padding(.leading, NTheme.Space.inset - NTheme.Space.s).padding(.bottom, NTheme.Space.m) }
        .overlay(alignment: .bottomTrailing) { shortcuts.padding(.trailing, NTheme.Space.inset - NTheme.Space.s).padding(.bottom, NTheme.Space.m) }
        .nAnimation(.page, value: page)
    }

    private enum Page: Hashable {
        case vaults
        case step(Int)
        case attempt

        var depth: Int {
            switch self {
            case .vaults: -1
            case .step(let step): step
            case .attempt: 99
            }
        }
    }

    /// With the app of another account there is nothing to fill in, even when the attempt fails.
    private var page: Page {
        if setup.isBusy || setup.lender != nil { return .attempt }
        return setup.vaults?.isShown == true ? .vaults : .step(setup.step)
    }

    /// The same service with a token instead of the browser, or the other way around.
    private var ways: some View {
        HStack(spacing: NTheme.Space.xs) {
            ForEach(setup.otherWays, id: \.auth) { way in
                NButton(ConnectionWords.use(way), kind: .ghost) { setup.use(way) }
            }
        }
    }

    /// For who has been here before.
    @ViewBuilder
    private var shortcuts: some View {
        if let vaults = setup.vaults, vaults.isShown {
            NButton(L("Usar a chave", "Use the key"), kind: .ghost) { vaults.isManual = true }.transition(.opacity)
        } else if !setup.isAtTheEnd, setup.lender == nil {
            NButton(setup.form.entry.inputs.isEmpty ? L("Já liguei", "It is already on") : L("Já tenho", "I already have it"), kind: .ghost) { setup.advance(toEnd: true) }.transition(.opacity)
        }
    }
}

// MARK: - A page

/// Nothing to fill in: the browser does it all.
private struct SignInView: View {
    let setup: SetupModel

    var body: some View {
        VStack(spacing: NTheme.Space.l) {
            if case .failed(let message) = setup.phase {
                Text(message).nText(.body, NTheme.textPrimary).multilineTextAlignment(.center).lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 440)
            }
            NButton(ConnectionWords.signIn(to: setup.form.entry), symbol: "arrow.up.right", kind: .primary, size: .large) { setup.submit() }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct SetupStepView: View {
    let model: ConnectionsModel
    @Bindable var setup: SetupModel
    let step: Int

    var body: some View {
        VStack(spacing: NTheme.Space.l) {
            Text(setup.steps[step].text.text)
                .nText(.heading, NTheme.textPrimary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
                .accessibilityAddTraits(.isHeader)
            if !setup.steps[step].copies.isEmpty {
                HStack(spacing: NTheme.Space.s) {
                    ForEach(setup.steps[step].copies, id: \.self) { CopyChip(text: $0, system: model.services.system) }
                }
            }
            if !setup.steps[step].choices.isEmpty { ChoicePicker(setup: setup, choices: setup.steps[step].choices) }
            if let page {
                NButton(page.title.text, symbol: "arrow.up.right", kind: .primary, size: .large) {
                    model.services.system.open(page.url)
                    setup.advance()
                }
            } else if step < setup.steps.count - 1 {
                // Several things to copy, one at a time: only the person knows when the last one is there.
                NButton(L("Continuar", "Continue"), kind: .primary, size: .large) { setup.advance() }
            }
            if step == setup.steps.count - 1 {
                if setup.form.entry.inputs.isEmpty { connect } else { ValueField(model: model, setup: setup) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Nothing to paste: what was done over there is enough.
    @ViewBuilder
    private var connect: some View {
        if case .failed(let message) = setup.phase { Caution(message).transition(.opacity) }
        NButton(L("Conectar", "Connect"), kind: .primary, size: .large) { setup.submit() }
    }

    private var page: SetupStep.Page? {
        let step = setup.steps[step]
        return step.choices.indices.contains(setup.choice) ? step.choices[setup.choice].page : step.page
    }
}

/// How much the assistant may do at the service. The page that opens has the permissions of the choice filled in.
private struct ChoicePicker: View {
    @Bindable var setup: SetupModel
    let choices: [SetupStep.Choice]

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            NSegmented(
                choices.enumerated().map { NOption($0.offset, $0.element.title.text) }, selection: $setup.choice,
                label: L("O que o Nocthly pode fazer", "What Nocthly may do")
            )
            if choices.indices.contains(setup.choice) {
                Text(choices[setup.choice].detail.text).nText(.caption, NTheme.textSecondary).multilineTextAlignment(.center)
                    .contentTransition(.opacity)
            }
        }
        .nAnimation(.control, value: setup.choice)
    }
}

/// Something to paste at the service. A click copies it, and says so.
struct CopyChip: View {
    let text: String
    let system: any SystemActions
    @State private var isCopied = false

    var body: some View {
        NButton(text, symbol: isCopied ? "checkmark" : "doc.on.doc") {
            system.copyToClipboard(text)
            isCopied = true
        }
        .accessibilityLabel(isCopied ? L("\(text), copiado", "\(text), copied") : L("Copiar \(text)", "Copy \(text)"))
        .task(id: isCopied) {
            guard isCopied else { return }
            try? await Task.sleep(for: .seconds(2))
            isCopied = false
        }
    }
}

/// One field for everything the service gives, and what is already there.
private struct ValueField: View {
    let model: ConnectionsModel
    @Bindable var setup: SetupModel
    @State private var isFocused = false
    @State private var isTargeted = false
    @State private var confirmsPicker = false
    @Environment(\.nHasKeyboard) private var hasKeyboard

    var body: some View {
        VStack(spacing: NTheme.Space.m) {
            HStack(alignment: .top, spacing: NTheme.Space.s) {
                NSecureField(
                    placeholder, text: $setup.paste, size: .large, error: problem, autofocus: true, isFocused: $isFocused,
                    onSubmit: accept
                )
                // Beside the line, whatever is said below it.
                Group {
                    if setup.paste.isEmpty { PasteChip(model: model) }
                    if canContinue { NButton(L("Continuar", "Continue"), kind: .primary, action: accept).transition(.opacity) }
                }
                .frame(height: 38)
            }
            .frame(maxWidth: 440)
            HStack(spacing: NTheme.Space.l) {
                if setup.form.entry.isPerVault {
                    HStack(spacing: NTheme.Space.s) {
                        Text(L("Porta", "Port")).nText(.caption, NTheme.textSecondary)
                        NTextField("27124", text: $setup.form.port).frame(width: 72).accessibilityLabel(L("Porta", "Port"))
                    }
                }
                if setup.form.entry.inputs.count > 1 {
                    ForEach(setup.form.entry.inputs) { ValueMark(setup: setup, input: $0) }
                }
                if takesFiles { NButton(L("Escolher o JSON", "Choose the JSON"), symbol: "doc", kind: .ghost, size: .small, action: chooseFile) }
            }
        }
        .padding(NTheme.Space.s)
        .background(NTheme.textPrimary.opacity(isTargeted ? 0.07 : 0), in: RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
        .dropDestination(for: URL.self) { urls, _ in takesFiles && read(urls.first) } isTargeted: { isTargeted = $0 && takesFiles }
        .onChange(of: isFocused && hasKeyboard) { _, isLit in if isLit { model.offerClipboard() } else { model.forgetOffer() } }
        .nAnimation(.control, value: canContinue)
        .nAnimation(.control, value: model.offer)
        .nAnimation(.control, value: isTargeted)
        .nConfirm(
            isPresented: $confirmsPicker, title: L("Abrir a janela de arquivos?", "Open the file window?"),
            message: L("Você está em uma chamada, e quem vê sua tela pode ver a janela.", "You are in a call, and whoever sees your screen may see the window."),
            confirmTitle: L("Abrir", "Open"), onConfirm: openPicker
        )
    }

    private var placeholder: String { L("Cole aqui", "Paste here") }

    /// The attempt's failure, or why the last paste does not serve.
    private var problem: String? {
        if let hint = setup.hint { return hint }
        if case .failed(let message) = setup.phase { return message }
        return nil
    }

    /// Values of a known shape go on by themselves. This is for the others, and for trying again.
    private var canContinue: Bool {
        if case .failed = setup.phase, setup.paste.isEmpty { return true }
        return !setup.paste.isEmpty
    }

    private func accept() {
        setup.accept()
        if setup.isBusy { model.notch.returnKeyboard() }
    }

    // MARK: The file

    private var takesFiles: Bool { setup.form.entry.inputs.contains { $0.kind == .clientID && $0.pattern.contains("googleusercontent") } }

    private func chooseFile() {
        Task { if await model.services.meetingControl.isInCall() { confirmsPicker = true } else { openPicker() } }
    }

    private func openPicker() {
        Task { _ = read(await model.services.system.pickFile(kinds: ["json"])) }
    }

    private func read(_ url: URL?) -> Bool {
        guard let url, let text = PastedValues.file(at: url) else { return false }
        setup.paste = text
        return true
    }
}

/// One of the values the field is waiting for, with a tick once it came.
private struct ValueMark: View {
    let setup: SetupModel
    let input: CatalogEntry.Input

    var body: some View {
        let isHere = setup.has(input)
        HStack(spacing: 6) {
            ZStack {
                if isHere { NCheckmark(size: 11) } else { Circle().stroke(NTheme.textTertiary, lineWidth: 1).frame(width: 9, height: 9) }
            }
            .frame(width: 12, height: 12)
            Text(input.label.text).nText(.caption, isHere ? NTheme.textPrimary : NTheme.textSecondary)
        }
        .nAnimation(.control, value: isHere)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(input.label.text)
        .accessibilityValue(isHere ? L("pronto", "done") : L("falta", "missing"))
    }
}

// MARK: - The attempt

private struct AttemptView: View {
    let model: ConnectionsModel
    let setup: SetupModel

    var body: some View {
        VStack(spacing: NTheme.Space.l) {
            switch setup.phase {
            case .done:
                NCheckmark(size: 30).transition(.opacity)
                Text(L("Conectado", "Connected")).nText(.heading, NTheme.textPrimary).transition(.opacity)
            case .connecting, .waiting:
                HStack(spacing: NTheme.Space.m) {
                    NSpinner(size: 15, color: NTheme.textSecondary)
                    Text(words).nText(.heading, NTheme.textPrimary).contentTransition(.opacity)
                }
                NButton(L("Cancelar", "Cancel"), kind: .ghost, action: cancel)
            case .failed(let message):
                Text(message).nText(.body, NTheme.textPrimary).multilineTextAlignment(.center).lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 440).transition(.opacity)
                NButton(L("Tentar de novo", "Try again"), kind: .primary) { setup.submit() }
            case .filling:
                EmptyView()
            }
            if setup.lender != nil, setup.phase != .done { otherApp }
        }
        .frame(maxWidth: .infinity)
        .nAnimation(.control, value: setup.phase)
        .accessibilityElement(children: .contain)
    }

    /// The company says no in the browser, and nobody tells this app about it. So the way out is always there.
    private var otherApp: some View {
        HStack(spacing: NTheme.Space.xs) {
            Text(ConnectionWords.otherApp(setup.form.entry.id)).nText(.caption, NTheme.textSecondary)
            NButton(L("Criar app", "Make an app"), size: .small) { setup.makeApp() }
        }
        .transition(.opacity)
    }

    private func cancel() {
        setup.cancel()
        // There is no page of the guide to go back to.
        if setup.lender != nil { model.goBack() }
    }

    private var words: String {
        if setup.phase == .waiting { return L("Continue no navegador", "Continue in the browser") }
        return setup.form.entry.auth.opensBrowser ? L("Abrindo o navegador", "Opening the browser") : L("Conectando", "Connecting")
    }
}
