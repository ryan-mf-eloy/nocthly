import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What turns the meetings into text. A service on the internet asks for its key right here, and is used once it works.
struct TranscriptionRow: View {
    let model: SettingsModel

    private var transcription: TranscriptionModel { model.transcription }

    var body: some View {
        @Bindable var transcription = transcription
        let shown = transcription.shown
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow(SettingID.transcription.title, detail: transcription.editing == nil ? shown.consequence : nil) {
                HStack(spacing: NTheme.Space.s) {
                    if shown.sendsAudio, transcription.editing == nil {
                        NMenu(icon: "ellipsis", label: L("Opções da \(shown.serviceName ?? "")", "\(shown.serviceName ?? "") options"), items: options(of: shown))
                            .transition(.opacity)
                    }
                    NPicker(
                        transcription.engines.map(\.option), selection: Binding(get: { shown }, set: { model.transcribe(with: $0) }),
                        label: SettingID.transcription.title
                    )
                }
            }
            if let engine = transcription.editing {
                TranscriptionKeyLine(engine: engine, model: model).transition(.opacity)
            } else if let problem = transcription.problem {
                ProblemText(problem).padding(.bottom, NTheme.Space.s)
            }
        }
        .setting(.transcription)
        .nAnimation(.control, value: shown)
        .nAnimation(.control, value: transcription.editing)
        .task { await transcription.load() }
        .nConfirm(
            isPresented: $transcription.isAskingToRemove,
            title: L("Remover a chave da \(transcription.removing?.serviceName ?? "")?", "Remove the \(transcription.removing?.serviceName ?? "") key?"),
            message: L("Ela sai das Chaves do macOS, e as reuniões voltam a ser transcritas neste Mac.",
                       "It leaves the macOS Keychain, and meetings are transcribed on this Mac again."),
            confirmTitle: L("Remover", "Remove"), isDestructive: true
        ) {
            guard let engine = transcription.removing else { return }
            Task { await transcription.removeKey(of: engine) }
        }
    }

    private func options(of engine: TranscriptionEngineID) -> [NMenuItem] {
        [
            NMenuItem(L("Trocar chave", "Replace key"), symbol: "key") { model.editTranscriptionKey(of: engine) },
            NMenuItem(L("Remover chave", "Remove key"), symbol: "trash", isDestructive: true) { transcription.removing = engine },
        ]
    }
}

/// The key, which saves itself when it is pasted and works. Nothing ever shows it again.
private struct TranscriptionKeyLine: View {
    let engine: TranscriptionEngineID
    let model: SettingsModel

    var body: some View {
        @Bindable var transcription = model.transcription
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            HStack(alignment: .top, spacing: NTheme.Space.xs) {
                NSecureField(
                    L("Cole a chave aqui", "Paste the key here"), text: $transcription.draft, error: transcription.problem, autofocus: true,
                    onSubmit: save
                )
                .onKeyPress(.escape) {
                    model.editTranscriptionKey(of: nil)
                    return .handled
                }
                .padding(.trailing, NTheme.Space.s)
                buttons.padding(.top, 2)
            }
            if let retention = engine.retention, transcription.problem == nil {
                CaptionText(retention)
                CaptionText(L(
                    "Menos de US$ 1 por hora de reunião, na sua conta. A chave fica só nas Chaves do macOS.",
                    "Less than US$1 per hour of meeting, on your account. The key stays in the macOS Keychain."
                ))
            }
        }
        .padding(.bottom, NTheme.Space.m)
        .onChange(of: transcription.draft) { old, new in
            if PastedKey.isPasted(from: old, to: new) { save() }
        }
        // Nobody comes back to a key half typed.
        .onDisappear { if transcription.editing == engine, !transcription.isTesting { transcription.edit(nil) } }
    }

    @ViewBuilder private var buttons: some View {
        if model.transcription.isTesting {
            NSpinner(size: 12, color: NTheme.textSecondary).frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
                .accessibilityLabel(L("Testando a chave", "Testing the key"))
        } else {
            if model.transcription.problem != nil, !model.transcription.draft.isEmpty {
                NButton(L("Tentar de novo", "Try again"), kind: .ghost, size: .small, action: save)
            } else if let page = engine.keyPage {
                NButton(L("Criar chave", "Create key"), symbol: "arrow.up.right", kind: .ghost, size: .small) { model.services.system.open(page) }
            }
            NIconButton("xmark", label: L("Cancelar", "Cancel")) { model.editTranscriptionKey(of: nil) }
        }
    }

    private func save() { Task { await model.saveTranscriptionKey() } }
}
