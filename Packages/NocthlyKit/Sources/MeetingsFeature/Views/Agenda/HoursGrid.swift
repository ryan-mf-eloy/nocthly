import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One or seven days by the hour. Events hang from their hour like little notches, in the colour of their calendar.
struct HoursGrid: View {
    private static let hourHeight: CGFloat = 44
    private static let gutter: CGFloat = 42
    private static let laneHeight: CGFloat = 20

    let model: MeetingsModel
    let span: AgendaSpan
    let items: [AgendaItem]
    @State private var position = ScrollPosition(edge: .top)
    @State private var width: CGFloat = NotchLayout.panelWidth - 2 * NTheme.Space.inset
    /// The person did not scroll yet, so what arrives late can still be brought into view.
    @State private var hasArrived = false

    private var clock: MeetingsClock { model.clock }
    private var dayWidth: CGFloat { max(width - Self.gutter, 1) / CGFloat(max(span.days.count, 1)) }

    var body: some View {
        let lane = LongLane(items, span: span)
        VStack(spacing: 0) {
            if span.view == .week { weekdays }
            if lane.lanes > 0 { long(lane) }
            NScroll(position: $position) { hours }
                .overlay(alignment: .top) { Rectangle().fill(NTheme.line).frame(height: NTheme.hairline) }
        }
        .padding(.horizontal, NTheme.Space.inset)
        .onGeometryChange(for: CGFloat.self) { $0.size.width - 2 * NTheme.Space.inset } action: { width = max($0, 1) }
        .onAppear { arrive() }
        .onChange(of: model.agenda.isLoading) { if !hasArrived { arrive() } }
    }

    /// The day starts at its first event, or shortly before now.
    private func arrive() {
        hasArrived = !model.agenda.isLoading
        let now = clock.now()
        let starts = span.days.flatMap { DayColumn(items, day: $0, calendar: clock.calendar).slots.map(\.top) }
        var first = starts.min() ?? 8
        if span.contains(now) { first = min(first, hour(of: now) - 1) }
        position.scrollTo(y: max(CGFloat(first) - 0.4, 0) * Self.hourHeight)
    }

    private func hour(of date: Date) -> Double {
        let parts = clock.calendar.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }

    // MARK: Above the hours

    private var weekdays: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.gutter, height: 1)
            ForEach(span.days, id: \.self) { day in
                QuietButton(action: { model.agenda.open(day) }) { isHovered in
                    HStack(spacing: 5) {
                        Text(MeetingText.weekday(day, clock: clock)).nText(.caption, isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                        DayNumber(day: day, clock: clock, isDim: false)
                    }
                    .frame(width: dayWidth, height: 28)
                }
                .accessibilityLabel(MeetingText.day(day, clock: clock))
                .accessibilityHint(L("Abre o dia", "Opens the day"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func long(_ lane: LongLane) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(lane.bars) { bar in
                LongEvent(item: bar.item, isSelected: model.agenda.selected == bar.id, clock: clock) { model.agenda.select(bar.item) }
                    .frame(width: max(CGFloat(bar.count) * dayWidth - 3, 1), height: Self.laneHeight - 3)
                    .offset(x: Self.gutter + CGFloat(bar.first) * dayWidth + 1.5, y: CGFloat(bar.lane) * Self.laneHeight)
            }
            ForEach(lane.hidden.keys.sorted(), id: \.self) { index in
                Text(verbatim: "+\(lane.hidden[index] ?? 0)").nText(.caption, NTheme.textSecondary)
                    .frame(width: dayWidth - 6, alignment: .trailing)
                    .offset(x: Self.gutter + CGFloat(index) * dayWidth, y: CGFloat(LongLane.limit) * Self.laneHeight - 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: CGFloat(lane.lanes) * Self.laneHeight + (lane.hidden.isEmpty ? 3 : 15), alignment: .top)
        .padding(.top, NTheme.Space.xs)
    }

    // MARK: The hours

    private var hours: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<24, id: \.self) { hour in
                HStack(alignment: .top, spacing: 0) {
                    Text(hour == 0 ? "" : MeetingText.hour(hour, clock: clock)).font(NTheme.Fonts.number(10, weight: .regular))
                        .foregroundStyle(NTheme.textTertiary)
                        .frame(width: Self.gutter - 8, alignment: .trailing)
                        .offset(y: -6)
                    Rectangle().fill(NTheme.line.opacity(0.6)).frame(height: NTheme.hairline).padding(.leading, 8)
                }
                .offset(y: CGFloat(hour) * Self.hourHeight)
            }
            .accessibilityHidden(true)
            if span.days.count > 1 { separators }
            ForEach(Array(span.days.enumerated()), id: \.element) { index, day in
                column(of: day).offset(x: Self.gutter + CGFloat(index) * dayWidth)
            }
            if span.contains(clock.now()) { nowLine }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: 24 * Self.hourHeight, alignment: .top)
        .padding(.vertical, NTheme.Space.s)
    }

    private var separators: some View {
        ForEach(1..<span.days.count, id: \.self) { index in
            Rectangle().fill(NTheme.line.opacity(0.5)).frame(width: NTheme.hairline, height: 24 * Self.hourHeight)
                .offset(x: Self.gutter + CGFloat(index) * dayWidth)
        }
        .accessibilityHidden(true)
    }

    private func column(of day: Date) -> some View {
        let now = clock.now(), room = dayWidth - 3
        return ZStack(alignment: .topLeading) {
            ForEach(DayColumn(items, day: day, calendar: clock.calendar).slots) { slot in
                let width = room / CGFloat(slot.columns), height = CGFloat(slot.bottom - slot.top) * Self.hourHeight
                HourEvent(
                    item: slot.item, width: width, height: height - 2, isSelected: model.agenda.selected == slot.id, isOver: slot.item.end <= now,
                    isWide: span.view == .day, clock: clock
                ) { model.agenda.select(slot.item) }
                    .frame(width: max(width - 1.5, 1), height: max(height - 2, 1))
                    .offset(x: 1.5 + CGFloat(slot.column) * width, y: CGFloat(slot.top) * Self.hourHeight + 0.5)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(MeetingText.day(day, clock: clock))
    }

    /// It has to stay true while the screen is open.
    private var nowLine: some View {
        TimelineView(.everyMinute) { _ in
            let now = clock.now(), index = span.days.lastIndex { $0 <= now } ?? 0
            HStack(spacing: 0) {
                Circle().fill(NTheme.textPrimary).frame(width: 7, height: 7)
                Capsule().fill(NTheme.textPrimary).frame(width: max(dayWidth - 5, 1), height: 1.5)
            }
            .offset(x: Self.gutter + CGFloat(index) * dayWidth - 3, y: CGFloat(hour(of: now)) * Self.hourHeight - 3.5)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The number of a day. Today's is the one in white.
struct DayNumber: View {
    let day: Date
    let clock: MeetingsClock
    let isDim: Bool

    var body: some View {
        let isToday = clock.calendar.isDate(day, inSameDayAs: clock.now())
        Text(verbatim: String(clock.calendar.component(.day, from: day)))
            .font(NTheme.Fonts.number(12, weight: isToday ? .semibold : .regular))
            .foregroundStyle(isToday ? NTheme.textOnLight : isDim ? NTheme.textTertiary : NTheme.textPrimary)
            .frame(minWidth: 20, minHeight: 20)
            .background { if isToday { Circle().fill(NTheme.textPrimary) } }
    }
}

private struct HourEvent: View {
    /// Less than this is a letter and three dots.
    private static let narrowest: CGFloat = 36

    let item: AgendaItem
    let width: CGFloat
    let height: CGFloat
    let isSelected: Bool
    let isOver: Bool
    let isWide: Bool
    let clock: MeetingsClock
    let action: @MainActor () -> Void

    var body: some View {
        let paint = item.paint
        QuietButton(action: action) { isHovered in
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: NTheme.Space.xs) {
                    if item.meeting != nil { Image(systemName: "waveform").font(NTheme.Fonts.symbol(9)) }
                    if isReadable { Text(item.name).nText(.captionStrong).lineLimit(height > 46 && !isWide ? 2 : 1) }
                    if isWide, height <= 32 { Text(hours).nText(.caption).opacity(0.75).lineLimit(1) }
                }
                if height > 32, width > 56 { Text(hours).nText(.caption).opacity(0.75).lineLimit(1) }
                if isWide, height > 60, let people = item.event?.attendees ?? item.meeting?.attendees, !people.isEmpty {
                    NAvatarStack(people, side: 16, limit: 6).padding(.top, 3)
                }
            }
            .foregroundStyle(isSelected ? paint.ink.color : paint.tint.color)
            .padding(.horizontal, width > 56 ? 8 : 5)
            .padding(.top, height < 24 ? 1 : 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: height < 24 ? .leading : .topLeading)
            .background { shape(paint, isHovered: isHovered) }
            .clipped()
            .opacity(isOver && !isSelected && !isHovered ? 0.6 : 1)
        }
        .nTooltip(isWide ? "" : item.name)
        .nAnimation(.control, value: isSelected)
        .accessibilityLabel(item.spoken(clock))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var isReadable: Bool { width >= Self.narrowest }

    private var hours: String { MeetingText.time(item.start, clock: clock) + (isWide ? " – " + MeetingText.time(item.end, clock: clock) : "") }

    /// Only a line around it while nobody said whether the person goes.
    @ViewBuilder
    private func shape(_ paint: EventPaint, isHovered: Bool) -> some View {
        let shape = NotchShape(topRadius: 3, bottomRadius: 7)
        if isSelected {
            shape.fill(paint.solid.color)
        } else if item.isUnanswered {
            shape.fill(paint.tint.color.opacity(isHovered ? 0.16 : 0.06))
                .overlay { shape.stroke(paint.tint.color.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 2])) }
        } else {
            shape.fill(paint.tint.color.opacity(isHovered ? 0.34 : 0.22))
        }
    }
}

private struct LongEvent: View {
    let item: AgendaItem
    let isSelected: Bool
    let clock: MeetingsClock
    let action: @MainActor () -> Void

    var body: some View {
        let paint = item.paint
        QuietButton(action: action) { isHovered in
            Text(item.name).nText(.caption).lineLimit(1)
                .foregroundStyle(isSelected ? paint.ink.color : paint.tint.color)
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(isSelected ? paint.solid.color : paint.tint.color.opacity(isHovered ? 0.34 : 0.22), in: Capsule())
        }
        .accessibilityLabel(item.spoken(clock))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
