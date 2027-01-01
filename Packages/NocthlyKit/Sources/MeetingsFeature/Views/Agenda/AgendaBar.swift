import NocthlyCore
import NocthlyDesign
import SwiftUI

/// How much to look at, and the way to other days.
struct AgendaBar: View {
    static let height: CGFloat = 40
    let agenda: AgendaModel
    let clock: MeetingsClock

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            NSegmented(
                [
                    NOption(AgendaView.upcoming, L("Próximas", "Upcoming")), NOption(.day, L("Dia", "Day")), NOption(.week, L("Semana", "Week")),
                    NOption(.month, L("Mês", "Month")),
                ],
                selection: Binding(get: { agenda.view }, set: { agenda.show($0) }), label: L("Visão da agenda", "View of the agenda")
            )
            Spacer(minLength: NTheme.Space.s)
            if let span = agenda.span {
                Group {
                    if !agenda.isAtToday { NButton(L("Hoje", "Today"), kind: .ghost, size: .small) { agenda.goToToday() }.transition(.opacity) }
                    Text(MeetingText.span(span, clock: clock)).nText(.label, NTheme.textPrimary).monospacedDigit().lineLimit(1)
                        .contentTransition(.numericText())
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 0) {
                        NIconButton("chevron.left", label: before) { agenda.move(by: -1) }
                        NIconButton("chevron.right", label: after) { agenda.move(by: 1) }
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(height: Self.height)
        .padding(.horizontal, NTheme.Space.inset)
        .nAnimation(.control, value: agenda.span)
    }

    private var before: String {
        switch agenda.view {
        case .upcoming, .day: L("Dia anterior", "Previous day")
        case .week: L("Semana anterior", "Previous week")
        case .month: L("Mês anterior", "Previous month")
        }
    }

    private var after: String {
        switch agenda.view {
        case .upcoming, .day: L("Próximo dia", "Next day")
        case .week: L("Próxima semana", "Next week")
        case .month: L("Próximo mês", "Next month")
        }
    }
}
