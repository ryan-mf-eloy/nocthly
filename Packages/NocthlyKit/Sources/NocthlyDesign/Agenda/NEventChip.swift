import NocthlyCore
import SwiftUI

/// The sign of an event: a small notch that hangs, in the colour of its calendar. Only an outline for what is in none.
public struct NEventMark: View {
    private let colorHex: String?

    /// - Parameter colorHex: `nil` for no event, and empty for one whose colour nobody knows.
    public init(_ colorHex: String?) { self.colorHex = colorHex }

    public var body: some View {
        let shape = NotchShape(topRadius: 2, bottomRadius: 4)
        Group {
            if let colorHex {
                shape.fill(Color.readable(hex: colorHex, or: NTheme.textSecondary))
            } else {
                shape.stroke(NTheme.textTertiary, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            }
        }
        .frame(width: 12, height: 8)
        .accessibilityHidden(true)
    }
}

public nonisolated enum NEventText {
    public static var none: String { L("Fora da agenda", "Not on the calendar") }

    /// "10:00 – 11:00".
    public static func hours(_ start: Date, _ end: Date, in calendar: Calendar) -> String {
        [start, end].map {
            $0.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.current.locale, calendar: calendar, timeZone: calendar.timeZone))
        }.joined(separator: " – ")
    }

    /// What tells an event apart beside something that may already have its name.
    public static func name(of event: LinkedEvent?, beside title: String, in calendar: Calendar) -> String {
        guard let event else { return none }
        return event.title.isEmpty || event.title == title ? hours(event.start, event.end, in: calendar) : event.title
    }
}

/// The event of the calendar that something belongs to, beside it. A click offers the others of that day, or none.
///
/// It is not there while there is nothing to tell and nothing to choose.
public struct NEventChip: View {
    private let event: LinkedEvent?
    private let title: String
    private let moment: Date
    private let services: AppServices
    private let calendar: Calendar
    private let isCompact: Bool
    private let isOpen: Bool
    private let maximum: CGFloat
    private let onSelect: @MainActor (CalendarEvent?) -> Void
    @State private var others: [CalendarEvent] = []

    /// - Parameters:
    ///   - title: of what it is beside. An event with the same name tells its hours instead.
    ///   - moment: when that was. The events of its day are offered, the nearest first.
    ///   - isCompact: only the sign, among the buttons of a header.
    ///   - isOpen: with the menu already open.
    ///   - onSelect: receives `nil` for none.
    public init(
        _ event: LinkedEvent?, beside title: String, at moment: Date, in services: AppServices, calendar: Calendar = .current,
        isCompact: Bool = false, isOpen: Bool = false, maximum: CGFloat = 190, onSelect: @escaping @MainActor (CalendarEvent?) -> Void
    ) {
        self.event = event
        self.title = title
        self.moment = moment
        self.services = services
        self.calendar = calendar
        self.isCompact = isCompact
        self.isOpen = isOpen
        self.maximum = maximum
        self.onSelect = onSelect
    }

    public var body: some View {
        ZStack {
            if event != nil || !others.isEmpty {
                let name = NEventText.name(of: event, beside: title, in: calendar)
                NMenu(items, label: L("Evento da agenda", "Calendar event"), startsOpen: isOpen) { isOpen in
                    if isCompact {
                        SignLabel(isOpen: isOpen) { NEventMark(event?.colorHex) }
                    } else {
                        NChipLabel(name, isOpen: isOpen, maximum: maximum) { NEventMark(event?.colorHex) }
                    }
                }
                .nTooltip(isCompact ? name : event?.calendarName ?? "")
                .accessibilityValue(name)
                .transition(.opacity)
            }
        }
        .nAnimation(.control, value: event)
        .nAnimation(.control, value: others.isEmpty)
        .task(id: calendar.startOfDay(for: moment)) { others = await services.calendar.candidates(near: moment, calendar: calendar) }
    }

    private var items: [NMenuItem] {
        var items: [NMenuItem] = []
        // Its calendar may be gone, or hidden now.
        if let event, !others.contains(where: { $0.id == event.id }) {
            items.append(.event(event, title: event.title.isEmpty ? title : event.title, detail: detail(of: event), isSelected: true) {})
        }
        items += others.prefix(8).map { other in
            let known = LinkedEvent(other)
            let title = other.title.isEmpty ? L("Sem título", "Untitled") : other.title
            return .event(known, title: title, detail: detail(of: known), isSelected: other.id == event?.id) { onSelect(other) }
        }
        return items + [.separator, .event(nil, title: NEventText.none, isSelected: event == nil) { onSelect(nil) }]
    }

    private func detail(of event: LinkedEvent) -> String {
        [NEventText.hours(event.start, event.end, in: calendar), event.calendarName].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// What is left of an event and of the earlier ones of its series: the meeting that was transcribed and the notes. It is
/// not there when there is nothing.
public struct NEventTrail: View {
    private let event: CalendarEvent
    private let services: AppServices
    private let notch: NotchModel
    private let calendar: Calendar
    @State private var trail = EventTrail()

    public init(_ event: CalendarEvent, in services: AppServices, notch: NotchModel, calendar: Calendar = .current) {
        self.event = event
        self.services = services
        self.notch = notch
        self.calendar = calendar
    }

    public var body: some View {
        ZStack {
            if !trail.isEmpty {
                let isAbout = trail.meeting != nil || !trail.notes.isEmpty
                NMenu(
                    icon: isAbout ? "text.page" : "clock.arrow.circlepath",
                    label: isAbout ? L("Transcrição e notas", "Transcript and notes") : L("Das outras vezes", "Earlier ones"), items: items
                )
                .transition(.opacity)
            }
        }
        .nAnimation(.control, value: trail)
        .task(id: event.id) { trail = await services.trail(of: event) }
    }

    private var items: [NMenuItem] {
        var items: [NMenuItem] = []
        if let meeting = trail.meeting { items.append(item(for: meeting, title: meeting.title)) }
        items += trail.notes.map { note in
            NMenuItem(note.title, symbol: "note.text") { notch.send(.open(.notes(note: note.id))) }
        }
        guard !trail.earlier.isEmpty else { return items }
        return items + [.header(L("Das outras vezes", "Earlier ones"))] + trail.earlier.map { item(for: $0, title: day(of: $0)) }
    }

    private func item(for meeting: Meeting, title: String) -> NMenuItem {
        NMenuItem(title, symbol: "waveform") { notch.send(.open(.meetings(meeting: meeting.id))) }
    }

    private func day(of meeting: Meeting) -> String {
        let style = Date.FormatStyle(locale: AppLanguage.current.locale, calendar: calendar, timeZone: calendar.timeZone)
        let text = meeting.startedAt.formatted(style.weekday(.wide).day().month(.wide))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
