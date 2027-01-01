import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A day, a week or a month, and below it what was picked there.
struct AgendaBoard: View {
    private struct Reading: Hashable {
        var span: AgendaSpan
        var project: UUID?
    }

    /// What the panel grows by for the one that was picked, so that the days stay where they are.
    static let detailHeight: CGFloat = 66
    let model: MeetingsModel
    let span: AgendaSpan

    private var agenda: AgendaModel { model.agenda }

    var body: some View {
        let items = agenda.items(with: model.list.groups.flatMap(\.meetings))
        VStack(spacing: 0) {
            if model.list.needsCalendar { CalendarOffer(list: model.list).padding(.horizontal, NTheme.Space.inset) }
            switch span.view {
            case .month: MonthGrid(model: model, span: span, items: items)
            case .upcoming, .day, .week: HoursGrid(model: model, span: span, items: items)
            }
            if let item = items.first(where: { $0.id == agenda.selected }) {
                AgendaDetail(model: model, item: item)
                    .frame(height: Self.detailHeight)
                    .padding(.horizontal, NTheme.Space.inset)
                    .overlay(alignment: .top) { Rectangle().fill(NTheme.line).frame(height: NTheme.hairline) }
                    .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
        .nAnimation(.control, value: agenda.selected)
        .task(id: Reading(span: span, project: model.list.projectID)) { await agenda.follow(in: model.list.projectID) }
    }
}

/// The one that was picked: when it is, and what can be done about it.
private struct AgendaDetail: View {
    let model: MeetingsModel
    let item: AgendaItem

    var body: some View {
        if let meeting = item.meeting {
            Lead(title: MeetingText.title(of: meeting)) {
                HeroTime(date: item.start, clock: model.clock)
            } detail: {
                Text(MeetingText.moment(of: item, clock: model.clock))
                if !meeting.attendees.isEmpty { NAvatarStack(meeting.attendees, side: 16, limit: 5) }
            } actions: {
                NButton(L("Ver a reunião", "See the meeting"), symbol: "waveform", kind: .primary) { model.open(meeting.id) }
            }
        } else if let event = item.event {
            EventLead(model: model, event: event, call: model.list.detected?.call, moment: MeetingText.moment(of: item, clock: model.clock))
        }
    }
}

extension AgendaItem {
    /// A meeting that was in no calendar has the colour of none.
    var paint: EventPaint { EventPaint(hex: colorHex.isEmpty && event == nil ? "#C8C8D0" : colorHex) }
    var name: String { title.isEmpty ? L("Sem título", "Untitled") : title }

    func spoken(_ clock: MeetingsClock) -> String {
        [name, MeetingText.moment(of: self, clock: clock), meeting == nil ? nil : L("acompanhada", "assisted")].compactMap(\.self).joined(separator: ", ")
    }
}
