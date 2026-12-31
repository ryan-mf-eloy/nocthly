import NocthlyCore
import SwiftUI

/// Several days, each a thin line with small notches and one quiet word at the end. A click opens a day where it is.
public struct NDayLines: View {
    private let events: [NEvent]
    private let fixedNow: Date?
    private let onOpen: (URL) -> Void
    @Environment(\.nFixedNow) private var sceneNow
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var openDay: Date?

    /// - Parameters:
    ///   - events: in any order. The free weekdays between them are shown too.
    ///   - openDay: a day that is open from the start.
    ///   - onOpen: receives the address of a call or of an event. Only web and mail addresses arrive here.
    public init(_ events: [NEvent], now: Date? = nil, openDay: Date? = nil, onOpen: @escaping (URL) -> Void) {
        self.events = events
        fixedNow = now
        self.onOpen = onOpen
        _openDay = State(initialValue: openDay)
    }

    public var body: some View {
        let format = WidgetFormat(now: fixedNow ?? sceneNow ?? Date())
        let layout = DayLinesLayout(events, now: format.now, calendar: format.calendar)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(layout.days.enumerated()), id: \.element.id) { index, day in
                let isOpen = openDay.map { format.calendar.isDate($0, inSameDayAs: day.date) } ?? false
                VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                    DayLine(day: day, events: events, isOpen: isOpen, order: index, format: format) { toggle(day, isOpen: isOpen) }
                    if isOpen {
                        NEventLine(day.events.map { inside(events[$0]) }, day: day.date, now: fixedNow, onOpen: onOpen)
                            .padding(.bottom, NTheme.Space.m)
                            .transition(.opacity)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// In the middle of a trip, its hours belong to other days.
    private func inside(_ event: NEvent) -> NEvent {
        var event = event
        event.isAllDay = event.takesWholeDays
        return event
    }

    private func toggle(_ day: DayLinesLayout.Day, isOpen: Bool) {
        withAnimation(NMotion.route.animation(reduced: reduceMotion)) { openDay = isOpen ? nil : day.date }
    }
}

private struct DayLine: View {
    let day: DayLinesLayout.Day
    let events: [NEvent]
    let isOpen: Bool
    let order: Int
    let format: WidgetFormat
    let onToggle: @MainActor () -> Void
    @State private var pointed: Int?

    var body: some View {
        if day.events.isEmpty {
            content(isHovered: false).accessibilityElement(children: .ignore).accessibilityLabel(spoken)
        } else {
            StatefulButton(action: onToggle) {
                Color.clear.frame(height: 40)
            } surface: { label, state in
                label
                    .overlay { content(isHovered: state.isHovered) }
                    .contentShape(Rectangle())
                    .focusRing(state.isFocused, in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
            }
            .accessibilityLabel(spoken)
            .accessibilityHint(isOpen ? L("Recolhe o dia", "Folds the day") : L("Abre o dia", "Opens the day"))
        }
    }

    private func content(isHovered: Bool) -> some View {
        HStack(spacing: NTheme.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: "\(format.calendar.component(.day, from: day.date))")
                    .nText(.heading, NTheme.textPrimary.opacity(day.isToday || isHovered || isOpen ? 1 : 0.6))
                    .monospacedDigit()
                Text(format.weekday(day.date)).nText(.caption, NTheme.textTertiary)
            }
            .frame(width: 58, alignment: .leading)
            MiniLine(day: day, events: events, pointed: $pointed, order: order)
                .frame(height: 13)
                .opacity(isOpen ? 0 : 1)
            Text(word)
                .nText(.caption, pointed == nil ? NTheme.textTertiary : NTheme.textPrimary)
                .lineLimit(1)
                .contentTransition(.opacity)
                .frame(width: 128, alignment: .trailing)
        }
        .frame(height: 40)
        .nAnimation(.press, value: pointed)
        .nAnimation(.press, value: isHovered)
    }

    /// The whole day in one word, or the event under the pointer.
    private var word: String {
        if let pointed {
            let event = events[pointed]
            return event.takesWholeDays ? event.title : "\(format.clock(event.start)) \(event.title)"
        }
        return day.summary(of: events)
    }

    private var spoken: String {
        let names = day.events.prefix(6).map { index in
            events[index].takesWholeDays ? events[index].title : "\(format.clock(events[index].start)) \(events[index].title)"
        }
        return ([format.title(ofDay: day.date)] + (names.isEmpty ? [L("livre", "free")] : names)).joined(separator: ", ")
    }
}

extension DayLinesLayout.Day {
    /// The whole day in one word. Free times are not events.
    nonisolated func summary(of all: [NEvent]) -> String {
        let busy = events.filter { all[$0].kind != .free }
        switch (busy.count, events.count) {
        case (1, _): return all[busy[0]].title
        case (0, 0): return L("livre", "free")
        case (0, 1): return L("1 horário livre", "1 free slot")
        case (0, let count): return L("\(count) horários livres", "\(count) free slots")
        case (let count, _): return L("\(count) eventos", "\(count) events")
        }
    }
}

private struct MiniNotch: View {
    let color: Color
    /// Dashed, as on the line of a day: nothing is there yet.
    let isOpen: Bool

    var body: some View {
        let shape = NotchShape(topRadius: 3, bottomRadius: 5)
        if isOpen {
            shape.stroke(color.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
        } else {
            shape.fill(color)
        }
    }
}

private struct MiniLine: View {
    let day: DayLinesLayout.Day
    let events: [NEvent]
    @Binding var pointed: Int?
    let order: Int
    @Environment(\.nEntrance) private var entrance
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                Rectangle().fill(NTheme.textPrimary.opacity(0.17)).frame(width: width, height: 1)
                if let now = day.now {
                    Rectangle().fill(NTheme.textPrimary).frame(width: width * now, height: 1)
                }
                ForEach(Array(day.marks.enumerated()), id: \.offset) { _, mark in
                    let event = events[mark.index]
                    let color = EventPaint(hex: event.colorHex).tint.color.opacity(day.isPast ? 0.4 : pointed == mark.index ? 1 : 0.85)
                    let length = max((mark.end - mark.start) * width - 1, 9)
                    if event.takesWholeDays {
                        Capsule().fill(color).frame(width: width, height: 3).offset(y: -1)
                    } else {
                        MiniNotch(color: color, isOpen: event.kind != .event)
                            .frame(width: length + 6, height: pointed == mark.index ? 15 : 12)
                            .scaleEffect(y: drop, anchor: .top)
                            .offset(x: min(mark.start * width, width - length) - 3)
                    }
                }
                if let now = day.now {
                    Circle().fill(NTheme.textPrimary).frame(width: 6, height: 6).offset(x: width * now - 3, y: -2.5)
                }
            }
            .contentShape(Rectangle().inset(by: -10))
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): pointed = mark(at: point.x / max(width, 1))
                case .ended: pointed = nil
                }
            }
        }
        .scaleEffect(x: isDrawn || reduceMotion ? 1 : 0, anchor: .leading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3).delay(NMotion.staggerDelay(at: order)), value: isDrawn)
        .onAppear { isDrawn = true }
    }

    private var drop: CGFloat { entrance.map { CGFloat($0) } ?? 1 }

    private func mark(at place: CGFloat) -> Int? {
        day.marks.last { place >= $0.start - 0.01 && place <= max($0.end, $0.start + 0.02) + 0.01 }?.index
    }
}
