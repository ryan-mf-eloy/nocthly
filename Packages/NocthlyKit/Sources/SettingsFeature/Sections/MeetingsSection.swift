import NocthlyCore
import NocthlyDesign
import SwiftUI

struct MeetingsSection: View {
    @Bindable var model: SettingsModel

    private var hasName: Bool { !model.settings.settings.general.userName.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage {
            SettingsLines {
                identity($settings.settings.general)
                SettingsRow(SettingID.meetingLanguage.title) {
                    NPicker(
                        MeetingLanguages.options(current: settings.settings.meetings.locale), selection: $settings.settings.meetings.locale,
                        label: SettingID.meetingLanguage.title
                    )
                }
                .setting(.meetingLanguage)
                NToggle(
                    SettingID.calledByName.title,
                    detail: hasName ? L("E sugere a resposta com suas notas e conexões", "And suggests an answer from your notes and connections")
                        : L("Precisa do seu nome", "Needs your name"),
                    isOn: $settings.settings.meetings.answersWhenCalled
                )
                .disabled(!hasName)
                .settingsLine()
                .setting(.calledByName)
                NToggle(
                    SettingID.automaticImages.title,
                    detail: L("Guarda as telas e usa no resumo", "Keeps the screens for the summary"),
                    isOn: $settings.settings.meetings.capturesSharedScreen
                )
                .settingsLine()
                .setting(.automaticImages)
                NToggle(
                    SettingID.audio.title, detail: L("Sem isto, fica só o texto", "Without it, only the text stays"),
                    isOn: $settings.settings.meetings.keepsAudio
                )
                .settingsLine()
                .setting(.audio)
                more($settings.settings.meetings)
            }
        }
        .nAnimation(.control, value: hasName)
        .modifier(ShorteningMeetings(model: model))
    }

    private func identity(_ general: Binding<AppSettings.General>) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(spacing: NTheme.Space.xl) {
                Text(SettingID.name.title).nText(.body, NTheme.textPrimary).lineLimit(1).fixedSize()
                DraftField(L("Seu nome", "Your name"), text: general.userName).accessibilityLabel(L("Seu nome", "Your name"))
            }
            if hasName { AliasEditor(aliases: general.userAliases, name: general.wrappedValue.userName).transition(.opacity) }
        }
        // The line of the last field stays apart from the one below the setting.
        .padding(.bottom, NTheme.Space.xs)
        .settingsLine()
        .setting(.name)
    }

    private func more(_ meetings: Binding<AppSettings.Meetings>) -> some View {
        SettingsFoldRow(title: L("Mais", "More"), isOpen: $model.unfolded[isOpen: .meetings]) {
            notices(meetings).setting(.noticesMeetings)
            NToggle(
                SettingID.insights.title, detail: L("Envia trechos à sua IA", "Sends parts of the text to your AI"), isOn: meetings.liveInsights
            )
            .settingsLine()
            .setting(.insights)
            NToggle(SettingID.meetingNote.title, isOn: meetings.createsNote).settingsLine().setting(.meetingNote)
            SettingsRow(SettingID.meetingDays.title) {
                let days = meetings.wrappedValue.keepsDays
                NSegmented(
                    MeetingShortening.options(current: days),
                    selection: Binding(get: { days }, set: { new in Task { await model.keepMeetings(for: new) } }),
                    label: SettingID.meetingDays.title
                )
            }
            .setting(.meetingDays)
            SettingsRow(SettingID.transcription.title, detail: consequence(of: meetings.wrappedValue.engine)) {
                NSegmented(
                    [NOption(.apple, "Apple"), NOption(.multilingual, L("Multilíngue", "Multilingual"))], selection: meetings.engine,
                    label: SettingID.transcription.title
                )
            }
            .setting(.transcription)
        }
    }

    /// How often a call is told about, and the apps whose calls are not.
    private func notices(_ meetings: Binding<AppSettings.Meetings>) -> some View {
        let muted = model.mutedApps, choice = meetings.wrappedValue.notices
        return VStack(alignment: .leading, spacing: 0) {
            SettingsRow(SettingID.noticesMeetings.title, detail: choice.consequence) {
                NSegmented(
                    MeetingNotices.allCases.map { NOption($0, $0.title) }, selection: meetings.notices, label: SettingID.noticesMeetings.title
                )
            }
            if choice != .never, !muted.isEmpty {
                WrapLayout(spacing: 6) {
                    Text(L("Sem aviso", "Muted")).nText(.caption, NTheme.textSecondary).frame(minHeight: NTheme.minimumTarget)
                    ForEach(muted) { app in
                        Chip(title: app.name, label: L("\(app.name). Voltar a avisar", "\(app.name). Tell again")) { model.unmute(app) } icon: {
                            NAppIcon(app.id, name: app.name, size: 16)
                        }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, NTheme.Space.s)
                .transition(.opacity)
            }
        }
        .nAnimation(.control, value: muted)
        .nAnimation(.control, value: choice)
    }

    /// The size is what nobody would guess.
    private func consequence(of engine: TranscriptionEngineID) -> String {
        switch engine {
        case .apple: L("Leve, uma língua por reunião", "Light, one language per meeting")
        case .multilingual: L("Várias línguas e vozes. Baixa 864 MB.", "Several languages and voices. Downloads 864 MB.")
        case .deepgram, .elevenLabs: L("O áudio vai para o serviço escolhido", "The audio goes to the service you choose")
        }
    }
}

private struct ShorteningMeetings: ViewModifier {
    @Bindable var model: SettingsModel

    func body(content: Content) -> some View {
        let shortening = model.shortening ?? MeetingShortening(days: 30, count: 1)
        content.nConfirm(
            isPresented: $model.isShortening, title: shortening.question, message: shortening.consequence,
            confirmTitle: L("Apagar", "Erase"), isDestructive: true
        ) { model.settings.settings.meetings.keepsDays = shortening.days }
    }
}

/// How often a call that begins is told about.
nonisolated enum MeetingNotices: CaseIterable {
    case always, once, never

    var title: String {
        switch self {
        case .always: L("Sempre", "Always")
        case .once: L("Uma vez", "Once")
        case .never: L("Nunca", "Never")
        }
    }

    /// What the choice does to a call that drops. The last one says it all.
    var consequence: String? {
        switch self {
        case .always: L("De novo quando a chamada cai e volta", "Again when the call drops and comes back")
        case .once: L("Por reunião, mesmo se a chamada cair e voltar", "Per meeting, even if the call drops and comes back")
        case .never: nil
        }
    }
}

nonisolated extension AppSettings.Meetings {
    var notices: MeetingNotices {
        get { !detectsMeetings ? .never : repeatsNotices ? .always : .once }
        set {
            detectsMeetings = newValue != .never
            if newValue != .never { repeatsNotices = newValue == .always }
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
