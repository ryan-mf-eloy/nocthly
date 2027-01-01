import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Six weeks. A day says what it has, and a click on it opens it.
struct MonthGrid: View {
    private static let lineHeight: CGFloat = 15
    private static let numberHeight: CGFloat = 22

    let model: MeetingsModel
    let span: AgendaSpan
    let items: [AgendaItem]

    private var clock: MeetingsClock { model.clock }

    var body: some View {
        let weeks = stride(from: 0, to: span.days.count, by: 7).map { Array(span.days[$0..<min($0 + 7, span.days.count)]) }
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(weeks.first ?? [], id: \.self) { day in
                    Text(MeetingText.weekday(day, clock: clock)).nText(.caption, NTheme.textSecondary).frame(maxWidth: .infinity)
                }
            }
            .frame(height: 18)
            .accessibilityHidden(true)
            GeometryReader { proxy in
                let height = proxy.size.height / CGFloat(max(weeks.count, 1))
                let lines = max(Int((height - Self.numberHeight - 1) / Self.lineHeight), 1)
                VStack(spacing: 0) {
                    ForEach(weeks, id: \.first) { week in
                        HStack(spacing: 0) {
                            ForEach(week, id: \.self) { MonthDay(model: model, span: span, day: $0, items: self.items(of: $0), lines: lines) }
                        }
                        .frame(height: height)
                        .overlay(alignment: .top) { Rectangle().fill(NTheme.line.opacity(0.7)).frame(height: NTheme.hairline) }
                    }
                }
            }
        }
        .padding(.horizontal, NTheme.Space.inset - NTheme.Space.xs)
        .padding(.bottom, NTheme.Space.s)
    }

    private func items(of day: Date) -> [AgendaItem] {
        guard let next = clock.calendar.date(byAdding: .day, value: 1, to: day) else { return [] }
        let found = items.filter { $0.touches(day, next) }
        return found.filter(\.isLong) + found.filter { !$0.isLong }
    }
}

private struct MonthDay: View {
    let model: MeetingsModel
    let span: AgendaSpan
    let day: Date
    let items: [AgendaItem]
    let lines: Int

    private var clock: MeetingsClock { model.clock }

    var body: some View {
        let isDim = !span.isMain(day, calendar: clock.calendar)
        // The last line says how many more there are.
        let shown = items.count > lines ? Array(items.prefix(lines - 1)) : items
        ZStack(alignment: .topLeading) {
            QuietButton(action: { model.agenda.open(day) }) { isHovered in
                RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous)
                    .fill(NTheme.textPrimary.opacity(isHovered ? 0.06 : 0))
                    .padding(1)
            }
            .accessibilityLabel(MeetingText.day(day, clock: clock))
            .accessibilityValue(items.isEmpty ? L("nada", "nothing") : items.count == 1 ? L("1 evento", "1 event") : L("\(items.count) eventos", "\(items.count) events"))
            .accessibilityHint(L("Abre o dia", "Opens the day"))
            VStack(alignment: .leading, spacing: 0) {
                DayNumber(day: day, clock: clock, isDim: isDim).frame(height: 22).allowsHitTesting(false)
                ForEach(shown) { item in
                    MonthEvent(item: item, isSelected: model.agenda.selected == item.id, clock: clock) { model.agenda.select(item) }
                }
                if items.count > shown.count {
                    Text(verbatim: shown.isEmpty ? String(items.count) : "+\(items.count - shown.count)").nText(.caption, NTheme.textSecondary)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, NTheme.Space.xs)
            .opacity(isDim ? 0.5 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }
}

private struct MonthEvent: View {
    let item: AgendaItem
    let isSelected: Bool
    let clock: MeetingsClock
    let action: @MainActor () -> Void

    var body: some View {
        let paint = item.paint
        QuietButton(action: action) { isHovered in
            HStack(spacing: NTheme.Space.xs) {
                if item.isLong {
                    Capsule().fill(paint.tint.color).frame(width: 8, height: 3)
                } else {
                    NotchShape(topRadius: 1, bottomRadius: 2.5)
                        .fill(paint.tint.color.opacity(item.isUnanswered ? 0.35 : 1)).frame(width: 7, height: 6)
                }
                Text(item.name).nText(.caption, isSelected || isHovered ? NTheme.textPrimary : NTheme.textSecondary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 3)
            .frame(height: 15)
            .background(NTheme.textPrimary.opacity(isSelected ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .nTooltip(item.isLong ? item.name : "\(MeetingText.time(item.start, clock: clock)) \(item.name)")
        .accessibilityLabel(item.spoken(clock))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
