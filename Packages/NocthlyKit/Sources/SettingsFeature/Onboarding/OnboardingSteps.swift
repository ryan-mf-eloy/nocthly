import NocthlyCore
import NocthlyDesign
import NocthlyShortcuts
import SwiftUI

/// What one step says and offers.
struct StepContent: View {
    let model: OnboardingModel
    let step: OnboardingFlow.Step

    var body: some View {
        switch step {
        case .welcome: WelcomeStep()
        case .done: DoneStep(hotkeys: model.hotkeys)
        case .shortcut:
            SplitStep(
                L("Um atalho para chamar", "A shortcut to call me"),
                L("Funciona em qualquer app. Aperte de novo e o painel some.", "It works in any app. Press it again and the panel is gone.")
            ) { ShortcutStep(model: model) }
        case .ai:
            SplitStep(
                L("Qual IA usar", "Which AI to use"),
                L("O Nocthly usa a que você já tem: uma assinatura, uma chave ou o modelo do próprio Mac.",
                  "Nocthly uses the one you already have: a subscription, a key or the Mac's own model.")
            ) { AIStep(model: model) }
        case .name:
            SplitStep(
                L("Como chamam você?", "What do people call you?"),
                L("Se disserem o seu nome em uma reunião, o Nocthly avisa na hora.",
                  "If someone says your name in a meeting, Nocthly tells you right away.")
            ) { NameStep(model: model) }
        case .permissions:
            SplitStep(
                L("O que o Nocthly pode usar", "What Nocthly may use"),
                L("Nada é obrigatório. O que faltar será pedido só quando for preciso.",
                  "Nothing is required. Whatever is missing is asked for only when it is needed.")
            ) { PermissionsStep(model: model) }
        case .stealth:
            SplitStep(
                L("Fora da tela dos outros", "Off other people's screens"),
                L("O Nocthly pede ao macOS para não aparecer quando você compartilha a tela. Melhor testar do que supor.",
                  "Nocthly asks macOS not to show it when you share your screen. Better to test than to assume.")
            ) { StealthStep(model: model) }
        }
    }
}

/// Text on the left, below the face, and the thing to do on the right.
private struct SplitStep<Content: View>: View {
    let title: String
    let text: String
    let content: Content

    init(_ title: String, _ text: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.text = text
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(NTheme.Fonts.display).accessibilityAddTraits(.isHeader)
                Text(text).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).lineSpacing(2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: OnboardingLayout.textWidth, alignment: .leading)
            .padding(.top, 138)
            .padding(.leading, OnboardingLayout.margin)
            Spacer(minLength: NTheme.Space.xxl)
            content
                .frame(maxHeight: .infinity, alignment: .center)
                .frame(width: OnboardingLayout.size.width - OnboardingLayout.cardX - OnboardingLayout.margin)
                .padding(.top, OnboardingLayout.cardTop)
                .padding(.bottom, OnboardingLayout.bottom)
                .padding(.trailing, OnboardingLayout.margin)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - First and last

private struct CentredText: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.system(size: 26, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Text(text).font(.system(size: 14)).foregroundStyle(NTheme.textSecondary).lineSpacing(3)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 400)
    }
}

private struct WelcomeStep: View {
    var body: some View {
        VStack(spacing: NTheme.Space.l) {
            CentredText(
                title: L("Oi, eu sou o Nocthly", "Hi, I'm Nocthly"),
                text: L("Moro no notch do seu Mac. Respondo perguntas, acompanho reuniões, guardo notas e capturo a tela, sem tirar você do que está fazendo.",
                        "I live in your Mac's notch. I answer questions, follow meetings, keep notes and capture the screen, without pulling you away from your work.")
            )
        }
        .padding(.top, 214)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct DoneStep: View {
    let hotkeys: HotkeyStore

    var body: some View {
        VStack(spacing: NTheme.Space.xl) {
            CentredText(
                title: L("Pronto", "All set"),
                text: L("Para abrir de novo, use o atalho ou clique no notch.", "To open it again, use the shortcut or click the notch.")
            )
            NKeyCaps(keys, size: .large)
        }
        .padding(.top, 214)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Leaving brings the default back if the shortcut was removed.
    private var keys: [String] {
        let keys = hotkeys.keys(for: .toggle)
        return keys.isEmpty ? HotkeyStore.inMemory().keys(for: .toggle) : keys
    }
}

// MARK: - Shortcut

private struct ShortcutStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(spacing: NTheme.Space.l) {
            NShortcutRecorder(
                hotkey: .toggle, size: .large, isLit: model.isPressed, store: model.hotkeys, preview: model.recorderPreview,
                onEvent: { model.recorder($0) }
            )
            status
        }
        .task { await model.rehearse() }
        .nAnimation(.control, value: model.didTest)
        .nAnimation(.control, value: model.isRecording)
    }

    private var status: some View {
        HStack(spacing: 6) {
            if model.didTest, !model.isRecording {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(NTheme.success)
            }
            Text(text).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .font(NTheme.Fonts.body)
        .foregroundStyle(model.didTest ? NTheme.textPrimary : NTheme.textSecondary)
        .frame(minHeight: 34)
        .opacity(model.isRecording ? 0 : 1)
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        if model.hotkeys[.toggle] == nil { return L("Grave um atalho para continuar com ele.", "Record a shortcut to go on with it.") }
        return model.didTest ? L("Funcionou", "It works") : L("Aperte agora para testar", "Press it now to test")
    }
}

// MARK: - AI

private struct AIStep: View {
    let model: OnboardingModel

    private var providers: ProvidersModel { model.shared.providers }

    var body: some View {
        NScroll {
            VStack(alignment: .leading, spacing: NTheme.Space.l) {
                if providers.states.isEmpty {
                    searching
                } else {
                    if !providers.ready.isEmpty { group(L("Prontas para usar", "Ready to use"), providers.ready) { ReadyProvider(id: $0, providers: providers) } }
                    group(L("Com uma chave de API", "With an API key"), pending(\.usesKey), row: card)
                    group(L("Com uma assinatura", "With a subscription"), pending(\.usesSubscription), row: card)
                }
            }
            .padding(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nAnimation(.control, value: providers.ready)
        }
        .task { await providers.load() }
        .modifier(KeyRemoval(providers: providers))
        .onChange(of: providers.ready.count) { old, new in
            if new > old, !providers.isChecking { model.celebrate() }
        }
    }

    private var searching: some View {
        HStack(spacing: NTheme.Space.s) {
            NSpinner(size: 14, color: NTheme.textSecondary)
            Text(L("Procurando no seu Mac…", "Looking on your Mac…")).foregroundStyle(NTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
    }

    private func pending(_ isIncluded: (BackendID) -> Bool) -> [BackendID] {
        providers.ids.filter { isIncluded($0) && !providers.isReady($0) }
    }

    private func card(_ id: BackendID) -> some View {
        ProviderCard(id: id, providers: providers, system: model.shared.services.system, isCompact: true)
    }

    @ViewBuilder
    private func group(_ title: String, _ ids: [BackendID], @ViewBuilder row: @escaping (BackendID) -> some View) -> some View {
        if !ids.isEmpty {
            SettingsGroup(title) {
                ForEach(ids, id: \.self) { row($0) }
            }
        }
    }
}

/// A provider that works, to pick as the assistant's.
private struct ReadyProvider: View {
    let id: BackendID
    let providers: ProvidersModel

    var body: some View {
        let isCurrent = providers.current == id
        SurfaceButton(isSelected: isCurrent, radius: NTheme.Radius.card) {
            providers.use(id)
        } label: { isHovered in
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                HStack(spacing: NTheme.Space.m) {
                    ServiceIcon(id: id.rawValue, name: id.displayName, size: 28).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(id.displayName).font(NTheme.Fonts.label).lineLimit(1)
                        Text(providers.presentation(for: id).status).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isCurrent ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(isCurrent ? NTheme.accentText : NTheme.textTertiary)
                }
                if isCurrent, let note = id.billingNote {
                    CaptionText(note)
                }
            }
            .settingsLine()
            .background(isHovered ? NTheme.surface : .clear, in: RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
        }
        .nAnimation(.control, value: isCurrent)
    }
}

// MARK: - Name

private struct NameStep: View {
    @Bindable var model: OnboardingModel
    @State private var name: String

    init(model: OnboardingModel) {
        self.model = model
        _name = State(initialValue: model.settings.settings.general.userName)
    }

    var body: some View {
        @Bindable var settings = model.settings
        VStack(alignment: .leading, spacing: NTheme.Space.l) {
            CallPreview(name: name)
            NTextField(L("Seu nome", "Your name"), text: $name, label: L("Nome", "Name"), autofocus: true, isFocused: $model.isTypingName) {
                settings.settings.general.userName = name
                model.advance(from: .name)
            }
            .modifier(DraftModifier(draft: $name, stored: $settings.settings.general.userName))
            AliasEditor(aliases: $settings.settings.general.userAliases, name: name, isTyping: $model.isTypingAlias)
        }
    }
}

/// The notice the person will get in a meeting, with the name being typed.
private struct CallPreview: View {
    let name: String

    var body: some View {
        let shown = name.trimmingCharacters(in: .whitespaces)
        HStack(spacing: NTheme.Space.m) {
            Image(systemName: "person.wave.2.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(NTheme.accentText)
                .frame(width: 30, height: 30)
                .background(NTheme.accent.opacity(0.18), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Chamaram você", "Someone called you")).font(NTheme.Fonts.label)
                Text(sentence(shown.isEmpty ? L("Seu nome", "Your name") : shown))
                    .font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(NTheme.Space.m)
        .background(NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
        .accessibilityHidden(true)
    }

    private func sentence(_ name: String) -> String {
        L("“\(name), você consegue mostrar os números?”", "“\(name), can you show the numbers?”")
    }
}

// MARK: - Permissions

private struct PermissionsStep: View {
    let model: OnboardingModel

    private var permissions: PermissionsModel { model.shared.permissions }

    var body: some View {
        NScroll {
            SettingsGroup {
                ForEach(PermissionsModel.order, id: \.self) { kind in
                    PermissionRow(kind: kind, permissions: permissions, isCompact: true) { act(on: kind) }.settingsLine()
                }
            }
            .padding(2)
        }
        .task { await permissions.refresh() }
        .task(id: permissions.waiting) { await permissions.followSystemSettings() }
    }

    private func act(on kind: PermissionKind) {
        Task {
            await permissions.act(on: kind)
            if permissions.statuses[kind] == .granted { model.celebrate() }
        }
    }
}

// MARK: - Hiding

private struct StealthStep: View {
    let model: OnboardingModel

    var body: some View {
        @Bindable var stealth = model.shared.stealth
        let permissions = model.shared.permissions
        SettingsGroup {
            NToggle(L("Ocultar o Nocthly", "Hide Nocthly"), isOn: $stealth.isHidden).settingsLine()
            StealthResult(stealth: stealth, permissions: permissions, isNarrow: true) {
                Task { await permissions.act(on: .screenRecording) }
            }
            .settingsLine()
        }
        .task {
            await permissions.refresh()
            await stealth.load(canCapture: permissions.canCaptureScreen)
        }
        .task(id: permissions.waiting) { await permissions.followSystemSettings() }
        .onChange(of: stealth.status) { _, status in
            if status == .hidden { model.celebrate() }
        }
    }
}
