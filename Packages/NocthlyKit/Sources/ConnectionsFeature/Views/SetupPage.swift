import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Connecting a service of the catalogue. With nothing to fill in it is only the wait for the browser.
struct SetupPage: View {
    let model: ConnectionsModel
    @Bindable var setup: SetupModel

    var body: some View {
        Group {
            if setup.form.entry.inputs.isEmpty {
                OneClickSetup(model: model, setup: setup)
            } else {
                HStack(alignment: .top, spacing: NTheme.Space.xxxl) {
                    SetupGuide(entry: setup.form.entry) { model.services.system.open(setup.form.entry.helpURL) }
                    SetupFields(model: model, setup: setup).frame(width: 300)
                }
                .padding(.top, NTheme.Space.l)
            }
        }
        .nAnimation(.control, value: setup.phase)
    }
}

private struct OneClickSetup: View {
    let model: ConnectionsModel
    let setup: SetupModel

    var body: some View {
        VStack(spacing: NTheme.Space.l) {
            ServiceIcon(id: setup.form.entry.id, name: setup.form.entry.name, size: 52)
            VStack(spacing: 6) {
                Text(title).font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary).accessibilityAddTraits(.isHeader)
                Text(message).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 360)
            buttons.padding(.top, NTheme.Space.xs)
        }
        .padding(.bottom, NTheme.Space.xxxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .takesKeys()
        .onKeyPress(.return) {
            guard !setup.isBusy else { return .ignored }
            setup.submit()
            return .handled
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if setup.isBusy {
            VStack(spacing: NTheme.Space.l) {
                NSpinner(size: 18)
                NButton(L("Cancelar", "Cancel")) { model.cancelSetup() }
            }
        } else {
            NButton(L("Tentar de novo", "Try again"), kind: .primary) { setup.submit() }
        }
    }

    private var title: String {
        switch setup.phase {
        case .waiting: L("Continue no navegador", "Continue in the browser")
        case .failed: L("Não deu para conectar", "Could not connect")
        case .filling: L("O login foi cancelado", "The sign-in was cancelled")
        case .connecting, .done: L("Conectando ao \(setup.form.entry.name)", "Connecting to \(setup.form.entry.name)")
        }
    }

    private var message: String {
        switch setup.phase {
        case .waiting:
            L("Entre na sua conta e autorize o Nocthly. Pode fechar o painel: a conexão termina sozinha.",
              "Sign in and authorize Nocthly. You can close the panel: the connection finishes on its own.")
        case .failed(let reason): reason
        case .filling: L("Nada foi conectado.", "Nothing was connected.")
        case .connecting, .done: L("O navegador vai abrir para você entrar.", "The browser will open for you to sign in.")
        }
    }
}

/// What the service brings and what to do there first.
private struct SetupGuide: View {
    let entry: CatalogEntry
    let onHelp: @MainActor () -> Void

    var body: some View {
        NScroll {
            VStack(alignment: .leading, spacing: NTheme.Space.xl) {
                HStack(spacing: NTheme.Space.m) {
                    ServiceIcon(id: entry.id, name: entry.name, size: 40).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name).font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Text(entry.summary.text).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(2)
                    }
                }
                VStack(alignment: .leading, spacing: NTheme.Space.l) {
                    ForEach(Array(entry.steps.enumerated()), id: \.offset) { index, step in
                        SetupStep(number: index + 1, text: step.text)
                    }
                }
                NButton(L("Ver o guia do serviço", "See the service's guide"), symbol: "arrow.up.right", size: .small, action: onHelp)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, NTheme.Space.xxl)
        }
    }
}

private struct SetupStep: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.m) {
            Text("\(number)")
                .font(NTheme.Fonts.number(11, weight: .semibold))
                .foregroundStyle(NTheme.textSecondary)
                .frame(width: 20, height: 20)
                .background(NTheme.surfaceActive, in: Circle())
            Text(text)
                .font(NTheme.Fonts.body)
                .foregroundStyle(NTheme.textPrimary.opacity(0.85))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SetupFields: View {
    let model: ConnectionsModel
    @Bindable var setup: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.l) {
            ForEach(Array(setup.form.entry.inputs.enumerated()), id: \.element.id) { index, input in
                SetupField(setup: setup, input: input, isFirst: index == 0)
            }
            .disabled(setup.isBusy)
            if case .failed(let reason) = setup.phase {
                NBanner(L("Não deu para conectar", "Could not connect"), message: reason, kind: .danger)
            }
            if setup.isBusy { waiting } else { connect }
        }
    }

    private var connect: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            NButton(
                setup.isNew ? L("Conectar", "Connect") : L("Salvar e conectar", "Save and connect"), kind: .primary, fillsWidth: true
            ) { setup.submit() }
            Text(L("As chaves ficam no Keychain deste Mac.", "Keys stay in this Mac's Keychain."))
                .font(NTheme.Fonts.caption)
                .foregroundStyle(NTheme.textSecondary)
                .frame(maxWidth: .infinity)
        }
    }

    private var waiting: some View {
        HStack(spacing: NTheme.Space.m) {
            NSpinner()
            Text(setup.phase == .waiting
                ? L("Continue no navegador", "Continue in the browser") : L("Conectando…", "Connecting…"))
                .font(NTheme.Fonts.label)
                .foregroundStyle(NTheme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: NTheme.Space.s)
            NButton(L("Cancelar", "Cancel"), size: .small) { model.cancelSetup() }
        }
        .frame(minHeight: 32)
    }
}

private struct SetupField: View {
    @Bindable var setup: SetupModel
    let input: CatalogEntry.Input
    let isFirst: Bool

    var body: some View {
        if input.isSecret {
            NSecureField(
                placeholder, text: $setup.form[input.kind], label: label,
                error: setup.problem(input), autofocus: isFirst, onSubmit: { setup.submit() }
            )
        } else {
            NTextField(
                placeholder, text: $setup.form[input.kind], label: label,
                error: setup.problem(input), autofocus: isFirst, onSubmit: { setup.submit() }
            )
        }
    }

    private var label: String {
        input.isRequired ? input.label.text : input.label.text + L(" (opcional)", " (optional)")
    }

    private var placeholder: String {
        setup.form.isKept(input) ? L("Guardado. Deixe vazio para manter.", "Saved. Leave empty to keep it.") : input.placeholder
    }
}
