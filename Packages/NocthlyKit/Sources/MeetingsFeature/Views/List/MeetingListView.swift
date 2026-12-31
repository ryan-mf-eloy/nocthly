import NocthlyCore
import NocthlyDesign
import SwiftUI

struct MeetingListView: View {
    let model: MeetingsModel
    let list: MeetingListModel

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            header
            current
            HStack(alignment: .top, spacing: NTheme.Space.xxl) {
                AgendaColumn(model: model, list: list).frame(width: 244)
                HistoryColumn(model: model, list: list).frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .nAnimation(.route, value: list.detected)
        .task { await list.followMeetings() }
        .task { await list.followCalendar() }
        .task { await list.followCalls() }
    }

    private var header: some View {
        ScreenHeader(gap: model.notch.notchSize.width) {
            Text(L("Reuniões", "Meetings")).font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
        } trailing: {
            if model.live == nil, list.detected == nil {
                NButton(L("Acompanhar agora", "Assist now"), symbol: "waveform", size: .small) {
                    model.ask(MeetingStartRequest())
                }
            }
        }
    }

    /// The meeting going on, or the call that could be.
    @ViewBuilder
    private var current: some View {
        if let live = model.live {
            LiveCard(live: live, clock: model.clock) { model.open(live.meetingID) }
        } else if let call = list.detected {
            DetectedCard(call: call) { model.ask(MeetingStartRequest(call: call)) }
                .transition(.opacity.combined(with: .offset(y: -8)))
        }
    }
}

private struct LiveCard: View {
    let live: LiveMeetingModel
    let clock: MeetingsClock
    let onOpen: @MainActor () -> Void

    var body: some View {
        NCard(tint: NTheme.accent, padding: NTheme.Space.m) {
            HStack(spacing: NTheme.Space.m) {
                SourceWaveforms(levels: live.levels, isActive: live.isListening, height: 20).padding(.leading, NTheme.Space.xs)
                VStack(alignment: .leading, spacing: 2) {
                    Text(MeetingText.title(of: live.meeting)).font(NTheme.Fonts.headline).lineLimit(1)
                    Text(status).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                }
                Spacer(minLength: NTheme.Space.s)
                ElapsedTime(meeting: live.meeting, isRunning: live.isRunning, clock: clock).foregroundStyle(NTheme.textSecondary)
                NButton(L("Abrir", "Open"), kind: .primary, size: .small, action: onOpen)
            }
        }
    }

    private var status: String {
        switch live.status {
        case .preparing: L("Preparando a escuta", "Getting ready to listen")
        case .listening: L("Ouvindo agora", "Listening now")
        case .finishing: L("Escrevendo o resumo", "Writing the summary")
        case .failed(let message): message
        }
    }
}

private struct DetectedCard: View {
    let call: DetectedMeeting
    let onAssist: @MainActor () -> Void

    var body: some View {
        NCard(tint: ServiceIcon.tint(id: nil, name: call.appName), padding: NTheme.Space.m) {
            HStack(spacing: NTheme.Space.m) {
                MeetingAppIcon(appName: call.appName, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(NTheme.Fonts.headline).lineLimit(1)
                    Text(detail).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                }
                Spacer(minLength: NTheme.Space.s)
                NButton(L("Acompanhar", "Assist"), symbol: "waveform", kind: .primary, size: .small, action: onAssist)
            }
        }
    }

    private var title: String {
        let title = call.title?.trimmingCharacters(in: .whitespaces) ?? ""
        return title.isEmpty ? L("Chamada em andamento", "A call is going on") : title
    }

    private var detail: String {
        call.appName.isEmpty
            ? L("O Nocthly ainda não está ouvindo.", "Nocthly is not listening yet.")
            : L("No \(call.appName) agora. O Nocthly ainda não está ouvindo.", "On \(call.appName) now. Nocthly is not listening yet.")
    }
}
