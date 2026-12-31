import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The step before listening. Nothing starts without the confirmation at the bottom.
struct ConsentView: View {
    let model: MeetingsModel
    let consent: ConsentModel
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.l) {
            ScreenHeader(gap: model.notch.notchSize.width) {
                BackButton { model.cancelConsent() }
                Text(L("Antes de começar", "Before starting")).font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            if let problem = consent.problem {
                NBanner(
                    L("A reunião não começou", "The meeting did not start"), message: problem, kind: .danger,
                    onClose: { consent.dismissProblem() }
                )
            }
            HStack(alignment: .top, spacing: NTheme.Space.xxl) {
                NScroll { ConsentExplanation(consent: consent) }.frame(maxWidth: .infinity)
                NScroll {
                    VStack(spacing: NTheme.Space.m) {
                        NoticeCard(consent: consent) { model.toast = .done(L("Aviso copiado", "Notice copied")) }
                        PermissionCard(consent: consent)
                    }
                }
                .frame(width: 320)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            ConsentFooter(consent: consent) { Task { await model.confirmConsent() } }
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.escape, .return, .space], phases: .down) { press in
            switch press.key {
            case .escape: model.cancelConsent()
            case .space: consent.hasToldParticipants.toggle()
            default:
                guard consent.canStart else { return .ignored }
                Task { await model.confirmConsent() }
            }
            return .handled
        }
        .onExitCommand { model.cancelConsent() }
        .task {
            isFocused = true
            // The answer may be given in System Settings, which does not tell anyone.
            repeat {
                await consent.readPermissions()
                try? await Task.sleep(for: .seconds(2))
            } while !Task.isCancelled && consent.microphone != .granted
        }
        .nAnimation(.control, value: consent.problem)
    }
}

/// What is heard, what stays and what leaves.
private struct ConsentExplanation: View {
    let consent: ConsentModel

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xl) {
            Text(consent.form.request.title).font(NTheme.Fonts.display).foregroundStyle(NTheme.textPrimary).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            point("ear", L("O que o Nocthly ouve", "What Nocthly hears"), consent.disclosure.listens).staggeredAppear(index: 0)
            point("laptopcomputer", L("O que fica neste Mac", "What stays on this Mac"), consent.disclosure.stays).staggeredAppear(index: 1)
            point("sparkles", L("O que vai para a IA", "What goes to the AI"), consent.disclosure.leaves).staggeredAppear(index: 2)
        }
        .padding(.bottom, NTheme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: NTheme.Space.m) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(NTheme.textPrimary)
                .frame(width: 32, height: 32)
                .background(NTheme.surface, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
                Text(text).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).lineSpacing(3)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The text for the chat of the call, in the language spoken there.
private struct NoticeCard: View {
    @Bindable var consent: ConsentModel
    let onCopy: @MainActor () -> Void

    var body: some View {
        NCard(padding: NTheme.Space.m) {
            VStack(alignment: .leading, spacing: NTheme.Space.m) {
                HStack(spacing: NTheme.Space.s) {
                    Text(L("Avise no chat", "Tell the chat")).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
                    Spacer(minLength: 0)
                    NSegmented(
                        [NOption(.portuguese, "Português"), NOption(.english, "English")], selection: $consent.noticeLanguage,
                        label: L("Idioma do aviso", "Notice language")
                    )
                }
                Text(consent.notice).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                NButton(L("Copiar aviso", "Copy notice"), symbol: "doc.on.doc", size: .small) {
                    consent.copyNotice()
                    onCopy()
                }
            }
        }
        .nAnimation(.control, value: consent.noticeLanguage)
    }
}

private struct PermissionCard: View {
    let consent: ConsentModel

    var body: some View {
        NCard(padding: NTheme.Space.m) {
            VStack(spacing: NTheme.Space.s) {
                row(.microphone, "mic", L("Microfone", "Microphone"), consent.microphone)
                Rectangle().fill(NTheme.line).frame(height: 1)
                row(.systemAudio, "speaker.wave.2", L("Áudio do sistema", "System audio"), consent.systemAudio)
            }
        }
    }

    private func row(_ kind: PermissionKind, _ symbol: String, _ title: String, _ status: PermissionStatus?) -> some View {
        HStack(spacing: NTheme.Space.s) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(NTheme.textSecondary).frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NTheme.Fonts.label).foregroundStyle(NTheme.textPrimary)
                if let detail = detail(kind, status) {
                    Text(detail).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            trailing(kind, status)
        }
        .frame(minHeight: 32)
    }

    @ViewBuilder
    private func trailing(_ kind: PermissionKind, _ status: PermissionStatus?) -> some View {
        switch status {
        case nil: EmptyView()
        case .granted:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(NTheme.success).accessibilityLabel(L("Permitido", "Allowed"))
        case .notDetermined where kind == .microphone:
            NButton(L("Permitir", "Allow"), size: .small) { Task { await consent.allow(kind) } }
        case .notDetermined, .denied, .unknown:
            NButton(L("Abrir Ajustes", "Open Settings"), size: .small) { Task { await consent.allow(kind) } }
        }
    }

    private func detail(_ kind: PermissionKind, _ status: PermissionStatus?) -> String? {
        switch (kind, status) {
        case (_, .granted), (_, nil): nil
        case (.microphone, .denied): L("Negado. Só os outros seriam transcritos.", "Denied. Only the others would be transcribed.")
        case (.microphone, _): L("Para transcrever o que você diz.", "To transcribe what you say.")
        case (_, .denied): L("Negado. Só você seria transcrito.", "Denied. Only you would be transcribed.")
        case (_, _): L("O macOS pergunta na primeira vez.", "macOS asks the first time.")
        }
    }
}

private struct ConsentFooter: View {
    @Bindable var consent: ConsentModel
    let onStart: @MainActor () -> Void

    var body: some View {
        HStack(spacing: NTheme.Space.l) {
            QuietButton(cornerRadius: NTheme.Radius.control, action: { consent.hasToldParticipants.toggle() }) { isHovered in
                HStack(spacing: NTheme.Space.m) {
                    CheckBox(isOn: consent.hasToldParticipants)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Avisei todos os participantes", "I told every participant"))
                            .font(NTheme.Fonts.label).foregroundStyle(NTheme.textPrimary)
                        Text(L("O Nocthly pergunta em toda reunião.", "Nocthly asks in every meeting."))
                            .font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, NTheme.Space.m)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(isHovered ? NTheme.surfaceActive : NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.control + 2, style: .continuous))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Avisei todos os participantes", "I told every participant"))
            .accessibilityValue(consent.hasToldParticipants ? L("Marcado", "Checked") : L("Desmarcado", "Not checked"))
            .accessibilityAddTraits([.isButton, .isToggle])
            .accessibilityAction { consent.hasToldParticipants.toggle() }
            NButton(L("Começar", "Start"), symbol: "waveform", kind: .primary, size: .large, isLoading: consent.isStarting, action: onStart)
                .disabled(!consent.canStart)
                .accessibilityHint(consent.canStart ? "" : L("Confirme antes que avisou os participantes", "First confirm that you told the participants"))
        }
    }
}
