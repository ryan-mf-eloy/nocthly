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
                SettingsRow(SettingID.meetingLanguage.title) {
                    NPicker(
                        MeetingLanguages.options(current: settings.settings.meetings.locale), selection: $settings.settings.meetings.locale,
                        label: SettingID.meetingLanguage.title
                    )
                }
                .setting(.meetingLanguage)
                TranscriptionRow(model: model)
                MeetingNoticeRow(model: model)
                calls($settings.settings.meetings.answersWhenCalled).setting(.calledByName)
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
        .modifier(ShorteningMeetings(model: model))
    }

    /// Nobody can be heard calling a name that is not known, so without one the line leads to where it is said.
    @ViewBuilder private func calls(_ isOn: Binding<Bool>) -> some View {
        if hasName {
            NToggle(
                SettingID.calledByName.title,
                detail: L("E sugere a resposta com suas notas e conexões", "And suggests an answer from your notes and connections"), isOn: isOn
            )
            .settingsLine()
        } else {
            SettingsRow(SettingID.calledByName.title, detail: L("Precisa do seu nome", "Needs your name")) {
                NButton(L("Informar nome", "Add my name"), size: .small) { model.seek(.name) }
            }
        }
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
        case .once: L("Mesmo se a chamada cair e voltar", "Even if the call drops and comes back")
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
