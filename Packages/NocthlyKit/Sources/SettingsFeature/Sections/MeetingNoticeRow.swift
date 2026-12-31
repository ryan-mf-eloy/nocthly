import NocthlyCore
import NocthlyDesign
import SwiftUI

/// How long before a meeting the notch says that it is coming. Several can be on, and none is off.
struct MeetingNoticeRow: View {
    let model: SettingsModel
    @State private var hasAgenda = true

    private var chosen: [Int] { model.settings.settings.meetings.minutesBefore }

    var body: some View {
        SettingsRow(SettingID.beforeMeetings.title, detail: hasAgenda ? MeetingLeads.summary(chosen) : L("Precisa da sua agenda", "Needs your calendar")) {
            if hasAgenda {
                HStack(spacing: 2) {
                    chip(L("Não", "Off"), label: L("Não avisar", "Do not tell me"), isOn: chosen.isEmpty) { choose([]) }
                    ForEach(EventNotices.leads, id: \.self) { lead in
                        chip("\(lead)", label: L("\(lead) minutos antes", "\(lead) minutes before"), isOn: chosen.contains(lead)) {
                            choose(MeetingLeads.toggled(lead, in: chosen))
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(SettingID.beforeMeetings.title)
            } else {
                NButton(L("Conectar agenda", "Connect calendar"), size: .small) { model.notch.send(.open(.connections)) }
            }
        }
        .setting(.beforeMeetings)
        .nAnimation(.control, value: chosen)
        .task { hasAgenda = await model.services.calendarAccess() == .granted }
    }

    private func choose(_ leads: [Int]) { model.settings.settings.meetings.minutesBefore = leads }

    private func chip(_ title: String, label: String, isOn: Bool, action: @escaping @MainActor () -> Void) -> some View {
        SurfaceButton(isSelected: isOn, radius: NTheme.minimumTarget / 2, action: action) { isHovered in
            Text(title).nText(.label, isOn || isHovered ? NTheme.textPrimary : NTheme.textSecondary).monospacedDigit()
                .padding(.horizontal, NTheme.Space.s)
                .frame(minWidth: 34, minHeight: NTheme.minimumTarget)
                .background(isOn ? NTheme.textPrimary.opacity(0.18) : isHovered ? NTheme.surface : .clear, in: Capsule())
        }
        .accessibilityLabel(label)
    }
}

nonisolated enum MeetingLeads {
    static func toggled(_ lead: Int, in leads: [Int]) -> [Int] {
        leads.contains(lead) ? leads.filter { $0 != lead } : (leads + [lead]).sorted()
    }

    /// "10 min antes, no notch", "5 e 30 min antes, no notch". `nil` when it is off.
    static func summary(_ leads: [Int]) -> String? {
        guard !leads.isEmpty else { return nil }
        let list = leads.sorted().map { String($0) }.formatted(.list(type: .and).locale(AppLanguage.current.locale))
        return L("\(list) min antes, no notch", "\(list) min before, in the notch")
    }
}
