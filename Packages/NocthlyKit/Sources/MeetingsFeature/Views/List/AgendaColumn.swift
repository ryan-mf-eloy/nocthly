import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Today and tomorrow.
struct AgendaColumn: View {
    let model: MeetingsModel
    let list: MeetingListModel

    var body: some View {
        // "In 5 min" has to stay true while the screen is open.
        TimelineView(.everyMinute) { _ in content(at: model.clock.now()) }
    }

    @ViewBuilder
    private func content(at now: Date) -> some View {
        let days = AgendaDay.upcoming(list.events, clock: model.clock)
        if days.isEmpty {
            AgendaPlaceholder(access: list.calendarAccess) { Task { await list.allowCalendar() } }
        } else {
            NScroll {
                VStack(alignment: .leading, spacing: NTheme.Space.m) {
                    ForEach(days) { day in
                        VStack(alignment: .leading, spacing: 6) {
                            NSectionHeader(day.title)
                            ForEach(Array(day.events.enumerated()), id: \.element.id) { index, event in
                                EventCard(
                                    event: event, moment: EventMoment(event, at: now), clock: model.clock,
                                    canAssist: model.live == nil && event.isMeeting,
                                    onJoin: { if let url = event.joinURL { model.services.system.open(url) } },
                                    onAssist: { model.ask(MeetingStartRequest(call: list.detected, event: event)) }
                                )
                                .staggeredAppear(index: index)
                            }
                        }
                    }
                }
                .padding(.bottom, NTheme.Space.l)
            }
        }
    }
}

private struct AgendaPlaceholder: View {
    let access: PermissionStatus?
    let onAllow: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            NSectionHeader(L("Agenda", "Agenda"))
            if access == nil || access == .granted {
                Text(L("Nada marcado para hoje nem amanhã.", "Nothing scheduled for today or tomorrow."))
                    .font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary)
                    .opacity(access == nil ? 0 : 1)
            } else {
                Text(L("Com acesso ao Calendário, suas próximas reuniões aparecem aqui.", "With access to Calendar, your next meetings show up here."))
                    .font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                NButton(L("Permitir o Calendário", "Allow Calendar"), size: .small, action: onAllow).padding(.top, NTheme.Space.xs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// An event in its calendar's colour. The one that is on, or about to be, offers its actions with words.
private struct EventCard: View {
    let event: CalendarEvent
    let moment: EventMoment
    let clock: MeetingsClock
    let canAssist: Bool
    let onJoin: @MainActor () -> Void
    let onAssist: @MainActor () -> Void

    private var color: Color { .readable(hex: event.colorHex) }
    private var isClose: Bool { moment != .later }
    private var hasActions: Bool { event.joinURL != nil || canAssist }

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            HStack(alignment: .center, spacing: NTheme.Space.xs) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title.isEmpty ? L("Sem título", "Untitled") : event.title)
                        .font(NTheme.Fonts.headline).foregroundStyle(color).lineLimit(1)
                    Text(time).font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(color.opacity(0.85)).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if hasActions, !isClose { icons }
            }
            if hasActions, isClose { buttons }
        }
        .padding(.leading, NTheme.Space.m + 2)
        .padding(.trailing, NTheme.Space.s)
        .padding(.vertical, NTheme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(isClose ? 0.2 : 0.11))
        .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 3) }
        .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.small + 2, style: .continuous))
    }

    private var time: String {
        let range = MeetingText.range(from: event.start, to: event.end, clock: clock)
        return moment.label.map { "\($0) · \(range)" } ?? range
    }

    private var icons: some View {
        HStack(spacing: 0) {
            if event.joinURL != nil { NIconButton("video", label: L("Entrar na chamada", "Join the call"), action: onJoin) }
            if canAssist { NIconButton("waveform", label: L("Acompanhar", "Assist"), action: onAssist) }
        }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            if event.joinURL != nil { NButton(L("Entrar", "Join"), symbol: "video.fill", size: .small, action: onJoin) }
            if canAssist { NButton(L("Acompanhar", "Assist"), symbol: "waveform", size: .small, action: onAssist) }
        }
    }
}
