import NocthlyCore
import NocthlyDesign
import SwiftUI

struct MeetingsSection: View {
    @Bindable var settings: SettingsStore

    private var hasName: Bool { !settings.settings.general.userName.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        SettingsPage {
            identity
            transcription
            during
            SettingsGroup(L("Depois", "Afterwards")) {
                NToggle(
                    L("Criar uma nota com o resumo", "Create a note with the summary"),
                    detail: L("Decisões, tarefas e perguntas em aberto", "Decisions, tasks and open questions"),
                    isOn: $settings.settings.meetings.createsNote
                )
                .settingsLine()
                NToggle(
                    L("Guardar o áudio", "Keep the audio"),
                    detail: L("Desligado, o som é descartado assim que vira texto", "When off, the sound is discarded as soon as it becomes text"),
                    isOn: $settings.settings.meetings.keepsAudio
                )
                .settingsLine()
            }
        }
    }

    private var identity: some View {
        SettingsGroup(
            L("Como chamam você", "What people call you"),
            footer: L("Em reuniões, o Nocthly presta atenção nestes nomes.", "In meetings, Nocthly listens for these names.")
        ) {
            VStack(alignment: .leading, spacing: NTheme.Space.m) {
                DraftField(L("Seu nome", "Your name"), text: $settings.settings.general.userName, label: L("Nome", "Name"))
                AliasEditor(aliases: $settings.settings.general.userAliases, name: settings.settings.general.userName)
            }
            .padding(.vertical, NTheme.Space.xs)
            .settingsLine()
        }
    }

    private var transcription: some View {
        SettingsGroup(L("Transcrição", "Transcription"), footer: L("O áudio nunca sai deste Mac.", "The audio never leaves this Mac.")) {
            VStack(spacing: NTheme.Space.s) {
                EngineChoice(engine: .apple, selection: $settings.settings.meetings.engine)
                EngineChoice(engine: .multilingual, selection: $settings.settings.meetings.engine)
            }
            .settingsLine()
            SettingsRow(L("Idioma das reuniões", "Meeting language"), detail: languageDetail) {
                NPicker(
                    MeetingLanguages.options(current: settings.settings.meetings.locale), selection: $settings.settings.meetings.locale,
                    label: L("Idioma das reuniões", "Meeting language")
                )
            }
        }
    }

    private var languageDetail: String {
        settings.settings.meetings.engine == .apple
            ? L("Um por reunião", "One per meeting")
            : L("Serve de apoio: o motor reconhece a língua sozinho", "Only a hint: the engine recognises the language itself")
    }

    private var during: some View {
        SettingsGroup(L("Durante a reunião", "During the meeting")) {
            NToggle(
                L("Perceber quando uma reunião começa", "Notice when a meeting starts"),
                detail: L("O Nocthly pergunta antes de acompanhar", "Nocthly asks before it follows along"),
                isOn: $settings.settings.meetings.detectsMeetings
            )
            .settingsLine()
            NToggle(
                L("Avisar quando chamarem você", "Tell me when someone calls me"),
                detail: hasName
                    ? L("E já trazer uma sugestão de resposta", "And bring a suggested answer")
                    : L("Escreva o seu nome acima para usar", "Write your name above to use it"),
                isOn: $settings.settings.meetings.answersWhenCalled
            )
            .disabled(!hasName)
            .settingsLine()
            NToggle(
                L("Mostrar ideias ao vivo", "Show live insights"),
                detail: L("Envia trechos do texto à IA que você escolheu", "Sends parts of the text to the AI you chose"),
                isOn: $settings.settings.meetings.liveInsights
            )
            .settingsLine()
            NToggle(
                L("Guardar a tela compartilhada", "Keep the shared screen"),
                detail: L("Uma imagem a cada mudança, também enviada à IA", "One image per change, also sent to the AI"),
                isOn: $settings.settings.meetings.capturesSharedScreen
            )
            .settingsLine()
        }
    }
}

/// The languages offered for transcription, in the interface language.
nonisolated enum MeetingLanguages {
    static let identifiers = [
        "pt-BR", "pt-PT", "en-US", "en-GB", "es-ES", "es-MX", "fr-FR", "de-DE", "it-IT", "ja-JP", "ko-KR", "zh-CN",
    ]

    static func options(current: String?) -> [NOption<String?>] {
        var all = identifiers
        if let current, !all.contains(current) { all.append(current) }
        return [NOption(nil, L("Do sistema", "System"))] + all.map { NOption($0, name(of: $0)) }
    }

    static func name(of identifier: String) -> String {
        let name = AppLanguage.current.locale.localizedString(forIdentifier: identifier) ?? identifier
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}

/// One of the two transcription engines, with what it costs.
private struct EngineChoice: View {
    let engine: TranscriptionEngineID
    @Binding var selection: TranscriptionEngineID

    private var isSelected: Bool { selection == engine }

    var body: some View {
        SurfaceButton(isSelected: isSelected, radius: NTheme.Radius.control + 2) {
            selection = engine
        } label: { isHovered in
            HStack(alignment: .top, spacing: NTheme.Space.m) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? NTheme.accentText : NTheme.textTertiary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(NTheme.Fonts.label)
                    CaptionText(detail)
                }
                Spacer(minLength: 0)
            }
            .padding(NTheme.Space.m)
            .background(isSelected || isHovered ? NTheme.surface : .clear, in: shape)
            .overlay { shape.strokeBorder(isSelected ? NTheme.accent.opacity(0.8) : NTheme.line) }
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control + 2, style: .continuous) }

    private var title: String {
        switch engine {
        case .apple: L("Apple", "Apple")
        case .multilingual: L("Multilíngue", "Multilingual")
        }
    }

    private var detail: String {
        switch engine {
        case .apple:
            L("Leve e rápido, com o modelo do próprio macOS.", "Light and fast, with the model that macOS provides.")
        case .multilingual:
            L("Entende línguas misturadas e separa as vozes. Baixa 864 MB na primeira reunião. Modelos Nemotron da NVIDIA, licença OpenMDW-1.1.",
              "Understands mixed languages and tells voices apart. Downloads 864 MB in the first meeting. NVIDIA Nemotron models, OpenMDW-1.1 licence.")
        }
    }
}
