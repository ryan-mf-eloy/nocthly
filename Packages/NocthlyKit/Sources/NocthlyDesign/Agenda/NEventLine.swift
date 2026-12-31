import NocthlyCore
import SwiftUI

/// One day as a line of time, with its events hanging from it like little notches. The face stands on the present.
///
/// The next event hangs the longest. Pointing at one, or clicking it, makes it drop further and shows the rest.
public struct NEventLine: View {
    private let events: [NEvent]
    private let day: Date?
    private let fixedNow: Date?
    private let onOpen: (URL) -> Void
    @Environment(\.nFixedNow) private var sceneNow
    @Environment(\.nEntrance) private var entrance
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var clock = Date()
    @State private var width = NotchLayout.panelWidth - 2 * NTheme.Space.inset
    @State private var position = ScrollPosition(edge: .leading)
    @State private var isDrawn = false
    @State private var isVisible = true
    /// Kept open by a click.
    @State private var chosen: Int?
    @State private var pointed: Int?

    /// - Parameters:
    ///   - events: of one day, in any order. All-day events are a coloured stretch of the line.
    ///   - now: a fixed present. Without it the face moves with the clock while the line can be seen.
    ///   - onOpen: receives the address of the call or of the event. Only web and mail addresses arrive here.
    public init(_ events: [NEvent], now: Date? = nil, onOpen: @escaping (URL) -> Void) {
        self.init(events, day: nil, now: now, onOpen: onOpen)
    }

    /// - Parameters:
    ///   - day: which one, for events that also go on in others.
    ///   - chosen: an event that is open from the start.
    init(_ events: [NEvent], day: Date? = nil, now: Date? = nil, chosen: Int? = nil, onOpen: @escaping (URL) -> Void) {
        self.events = events
        self.day = day
        fixedNow = now
        self.onOpen = onOpen
        _chosen = State(initialValue: chosen)
    }

    public var body: some View {
        let format = WidgetFormat(now: now)
        let layout = EventLineLayout(events, day: day, now: now, width: width, calendar: format.calendar)
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            if !layout.allDay.isEmpty { AllDayNames(events: layout.allDay.map { events[$0] }) }
            if layout.width > width + 1 {
                NScroll(.horizontal, showsIndicator: false, position: $position) { line(layout, format) }
            } else {
                line(layout, format)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear { appear(layout) }
        .onScrollVisibilityChange(threshold: 0.01) { isVisible = $0 }
        .task(id: isVisible) { await followTheClock() }
        .accessibilityElement(children: .contain)
    }

    private var now: Date { fixedNow ?? sceneNow ?? clock }

    private func appear(_ layout: EventLineLayout) {
        isDrawn = true
        if layout.width > width + 1 {
            let focus = layout.now ?? layout.notches.first { $0.role == .next }?.x ?? 0
            position.scrollTo(x: max(focus - width * 0.25, 0))
        }
    }

    /// The face moves two points a minute. Nothing runs while the line is out of sight.
    private func followTheClock() async {
        guard isVisible, fixedNow == nil, sceneNow == nil else { return }
        while !Task.isCancelled {
            withAnimation(NMotion.control.animation(reduced: reduceMotion)) { clock = Date() }
            let seconds = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
            try? await Task.sleep(for: .seconds(60 - seconds), tolerance: .seconds(1))
        }
    }

    // MARK: Drawing

    private func line(_ layout: EventLineLayout, _ format: WidgetFormat) -> some View {
        let open = pointed ?? chosen
        // Room for whatever may drop further, so that pointing never moves what comes after the line.
        let reserve = layout.notches.contains { $0.role == .next } ? max(layout.depth, EventLineLayout.openHeight) : layout.depth
        return ZStack(alignment: .topLeading) {
            ForEach(Array(inOrderOfTime(layout).enumerated()), id: \.offset) { order, notch in
                HangingEvent(
                    event: events[notch.index], notch: notch, openFrame: layout.openFrame(of: notch), isOpen: open == notch.index,
                    isCut: layout.notches.contains { $0.lane > 0 }, clearance: clearance(for: notch, in: layout), format: format,
                    onToggle: { toggle(notch.index) }, onOpen: { if LinkPolicy.allows($0) { onOpen($0) } }
                )
                .modifier(Dropping(isDrawn: isDrawn, order: order, count: layout.notches.count))
                .offset(x: open == notch.index ? layout.openFrame(of: notch).minX : notch.x)
                .zIndex(open == notch.index ? 20 : 10 - Double(notch.lane))
            }
            axis(layout, format).zIndex(15)
            if let now = layout.now {
                NowFace()
                    .scaleEffect(isDrawn || reduceMotion ? 1 : 0.4)
                    .opacity(shown ? 1 : 0)
                    .animation(NMotion.compact.animation(reduced: reduceMotion).delay(0.12), value: isDrawn)
                    .offset(x: now - NowFace.side / 2, y: -NowFace.side / 2)
                    .zIndex(30)
            }
        }
        .frame(width: layout.width, alignment: .topLeading)
        .frame(minHeight: reserve, alignment: .topLeading)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): aim(at: layout.notch(at: point, open: pointed ?? chosen), in: layout)
            case .ended: aim(at: nil, in: layout)
            }
        }
        .padding(.top, NowFace.side)
    }

    private var shown: Bool { entrance.map { $0 > 0.2 } ?? isDrawn }

    private func axis(_ layout: EventLineLayout, _ format: WidgetFormat) -> some View {
        let length = entrance ?? (isDrawn || reduceMotion ? 1 : 0)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(NTheme.textPrimary.opacity(0.17)).frame(width: layout.width, height: 1)
            Rectangle().fill(NTheme.textPrimary).frame(width: layout.elapsed, height: 1)
            ForEach(Array(layout.allDay.prefix(3).enumerated()), id: \.offset) { level, index in
                Capsule().fill(EventPaint(hex: events[index].colorHex).tint.color)
                    .frame(width: layout.width, height: 3)
                    .offset(y: -1 - CGFloat(level) * 4)
            }
        }
        .offset(y: -0.5)
        .scaleEffect(x: length, anchor: .leading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.36), value: isDrawn)
        .overlay(alignment: .topLeading) {
            ForEach(layout.hours, id: \.date) { hour in
                // The face takes the place of the hour it covers.
                let isCovered = layout.now.map { abs($0 - hour.x) < 24 } ?? false
                VStack(spacing: 3) {
                    Text(format.hour(hour.date)).nText(.caption, NTheme.textTertiary).monospacedDigit().fixedSize()
                    Rectangle().fill(NTheme.textPrimary.opacity(layout.allDay.isEmpty ? 0.25 : 0)).frame(width: 1, height: 4)
                }
                .frame(width: 44, height: 22, alignment: .bottom)
                .opacity(isCovered || !shown ? 0 : 1)
                .offset(x: hour.x - 22, y: -22)
            }
            .animation(NMotion.fade, value: isDrawn)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func inOrderOfTime(_ layout: EventLineLayout) -> [EventLineLayout.Notch] {
        layout.notches.sorted { (events[$0.index].start, $0.index) < (events[$1.index].start, $1.index) }
    }

    /// The face hangs a little below the line, over whatever is going on.
    private func clearance(for notch: EventLineLayout.Notch, in layout: EventLineLayout) -> CGFloat {
        guard let now = layout.now, notch.top == 0, now > notch.x - 12, now < notch.maxX + 12 else { return 0 }
        return 8
    }

    // MARK: Pointing

    private func aim(at index: Int?, in layout: EventLineLayout) {
        // Without a next event there is no room kept for a notch to drop into: it opens only with a click.
        guard index == nil || layout.notches.contains(where: { $0.role == .next }), pointed != index else { return }
        withAnimation(NMotion.compact.animation(reduced: reduceMotion)) { pointed = index }
    }

    private func toggle(_ index: Int) {
        withAnimation(NMotion.compact.animation(reduced: reduceMotion)) { chosen = chosen == index ? nil : index }
    }
}

/// White, on the line, at the present.
private struct NowFace: View {
    static let side: CGFloat = 26

    var body: some View {
        FaceView()
            .foregroundStyle(NTheme.textOnLight)
            .frame(height: 14)
            .frame(width: Self.side, height: Self.side)
            .background(NTheme.textPrimary, in: Circle())
            .background { Circle().fill(NTheme.panel).padding(-2.5) }
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(L("Agora", "Now"))
    }
}

private struct AllDayNames: View {
    let events: [NEvent]

    var body: some View {
        HStack(spacing: NTheme.Space.l) {
            ForEach(Array(events.prefix(3).enumerated()), id: \.offset) { _, event in
                HStack(spacing: 6) {
                    Capsule().fill(EventPaint(hex: event.colorHex).tint.color).frame(width: 12, height: 3)
                    Text(event.title).nText(.caption, NTheme.textSecondary).lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("\(event.title), dia inteiro", "\(event.title), all day"))
            }
            if events.count > 3 { Text(verbatim: "+\(events.count - 3)").nText(.caption, NTheme.textTertiary) }
        }
    }
}

// MARK: - One event

private struct HangingEvent: View {
    let event: NEvent
    let notch: EventLineLayout.Notch
    let openFrame: CGRect
    let isOpen: Bool
    /// Some event hangs behind another, so a dark edge tells them apart.
    let isCut: Bool
    let clearance: CGFloat
    let format: WidgetFormat
    let onToggle: @MainActor () -> Void
    let onOpen: (URL) -> Void
    @Environment(\.nDrop) private var drop
    private static let footMargin: CGFloat = 9

    var body: some View {
        StatefulButton(action: onToggle) {
            texts
                .padding(.horizontal, 11)
                .padding(.top, (isOpen ? 0 : notch.top) + 10 + clearance)
                .frame(width: width, height: height, alignment: .topLeading)
                .clipped()
                .opacity(drop > 0.75 ? 1 : 0)
        } surface: { label, state in
            label
                .background { shape(isHovered: state.isHovered) }
                .contentShape(Rectangle())
                .focusRing(state.isFocused, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .accessibilityLabel(spoken)
        .accessibilityHint(isOpen ? "" : L("Mostra os detalhes", "Shows the details"))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .overlay(alignment: .bottom) {
            if showsFoot, drop > 0.75 {
                foot
                    .padding(.horizontal, Self.footMargin)
                    .padding(.bottom, Self.footMargin)
                    .frame(width: width)
                    .transition(.opacity)
            }
        }
    }

    private var width: CGFloat { isOpen ? openFrame.width : notch.width }
    private var height: CGFloat { isOpen ? openFrame.height : notch.bottom }
    private var isSolid: Bool { (isOpen || notch.role == .next) && notch.role != .open }
    private var paint: EventPaint { EventPaint(hex: event.colorHex) }

    // MARK: Words

    @ViewBuilder private var texts: some View {
        // A name of two letters and dots says nothing: the colour and the place are enough until it opens.
        if isOpen || notch.width >= 44 {
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .nText(notch.role == .next || isOpen ? .title : notch.role == .past ? .body : .label, titleColor)
                    .lineLimit(isOpen || notch.role == .next ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                if let support, isOpen || notch.height >= 50 {
                    Text(support).nText(.caption, supportColor).monospacedDigit().lineLimit(1)
                }
                if isOpen, let place = event.place ?? event.calendar {
                    Text(place).nText(.caption, supportColor).lineLimit(1).transition(.opacity)
                }
            }
            .multilineTextAlignment(.leading)
        }
    }

    private var support: String? {
        switch notch.role {
        case .open where event.kind == .free: format.length(from: event.start, to: event.end)
        case .later where !isOpen: format.clock(event.start)
        // Both hours would be cut.
        case .next where !isOpen && notch.width < 104: format.clock(event.start)
        default: format.hours(from: event.start, to: event.end)
        }
    }

    private var titleColor: Color {
        if isSolid { return paint.ink.color }
        return NTheme.textPrimary.opacity(notch.role == .past ? 0.5 : notch.role == .open ? 0.75 : 1)
    }

    private var supportColor: Color {
        isSolid ? paint.ink.withOpacity(0.72).color : notch.role == .open ? NTheme.textTertiary : NTheme.textSecondary
    }

    // MARK: Shape

    private var radius: CGFloat {
        if isOpen || notch.role == .next { return 18 }
        return notch.role == .past ? 11 : 14
    }

    private func shape(isHovered: Bool) -> some View {
        // With less motion the notch is there at once, and only fades.
        let outline = HangingShape(drop: drop, bottomRadius: min(radius, width / 2 - 1))
        return ZStack {
            outline.fill(NTheme.panel)
            if isCut { outline.stroke(NTheme.panel, lineWidth: 3) }
            if isSolid {
                outline.fill(paint.solid.color)
            } else if notch.role == .open {
                outline.fill(NTheme.textPrimary.opacity(isHovered || isOpen ? 0.07 : 0))
                outline.stroke(NTheme.textPrimary.opacity(0.34), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            } else {
                let strength = notch.role == .past ? 0.5 : 1.0
                outline.fill(LinearGradient(
                    colors: [paint.tint.withOpacity(0.17 * strength).color, paint.tint.withOpacity((isHovered ? 0.55 : 0.42) * strength).color],
                    startPoint: .top, endPoint: .bottom
                ))
            }
        }
    }

    // MARK: People and links

    private var showsFoot: Bool {
        guard isOpen || notch.role == .next else { return false }
        return !event.people.isEmpty || event.joinURL != nil || (isOpen && event.url != nil)
    }

    private var opensCalendar: Bool { isOpen && (event.url.map(LinkPolicy.allows) ?? false) }
    private var joins: Bool { event.joinURL.map(LinkPolicy.allows) ?? false }
    private var namesJoin: Bool { width >= 190 }

    /// What the buttons leave of the foot. "Entrar" makes the widest one.
    private var roomForPeople: CGFloat {
        width - 2 * Self.footMargin - 6 - (opensCalendar ? 34 : 0) - (joins ? (namesJoin ? 84 : 42) : 0)
    }

    private var foot: some View {
        HStack(spacing: 6) {
            if !event.people.isEmpty {
                PeopleOnColor(names: event.people, room: roomForPeople, ring: paint.solid.color)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            if opensCalendar, let url = event.url {
                FootButton(symbol: "arrow.up.right", label: L("Abrir no calendário", "Open in the calendar"), paint: paint) { onOpen(url) }
            }
            if joins, let url = event.joinURL {
                JoinButton(url: url, isNamed: namesJoin, paint: paint) { onOpen(url) }
            }
        }
        .frame(height: 28)
    }

    private var spoken: String {
        var parts = [event.title, format.hours(from: event.start, to: event.end)]
        if event.kind == .proposed { parts.append(L("proposta", "proposed")) }
        if let place = event.place { parts.append(place) }
        if !event.people.isEmpty { parts.append(WidgetFormat.people(event.people, limit: 6)) }
        if notch.role == .past { parts.append(L("já passou", "already over")) }
        return parts.joined(separator: ", ")
    }
}

/// The notch of the panel, small. `drop` is how much of its length has come out of the line.
private nonisolated struct HangingShape: Shape {
    var drop: CGFloat
    var bottomRadius: CGFloat
    private static let flare: CGFloat = 7

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(drop, bottomRadius) }
        set {
            drop = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        // The corners at the top reach beyond the event on both sides.
        NotchShape(topRadius: Self.flare, bottomRadius: bottomRadius).path(in: CGRect(
            x: rect.minX - Self.flare, y: rect.minY, width: rect.width + 2 * Self.flare, height: max(rect.height * drop, 0.5)
        ))
    }
}

/// Faces side by side on a coloured ground, as many as fit.
private struct PeopleOnColor: View {
    private static let side: CGFloat = 20
    let names: [String]
    let room: CGFloat
    let ring: Color

    var body: some View {
        let shown = names.prefix(AvatarRow.shown(of: names.count, side: Self.side, in: room))
        let colors = PeopleColors(names)
        HStack(spacing: -AvatarRow.overlap(Self.side)) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, name in
                NAvatar(name: name, side: Self.side, colors: colors)
                    .overlay { Circle().stroke(ring, lineWidth: AvatarRow.gap).padding(-AvatarRow.gap / 2) }
                    .zIndex(Double(names.count - index))
            }
            if names.count > shown.count {
                Text(verbatim: "+\(names.count - shown.count)")
                    .nText(.captionStrong, NTheme.textOnLight.opacity(0.72))
                    .fixedSize()
                    .padding(.leading, AvatarRow.overlap(Self.side) + NTheme.Space.xs)
            }
        }
    }
}

/// The way into the call: the mark of the service that hosts it.
private struct JoinButton: View {
    let url: URL
    let isNamed: Bool
    let paint: EventPaint
    let action: @MainActor () -> Void

    var body: some View {
        let service = CallService.of(url)
        StatefulButton(action: action) {
            HStack(spacing: 6) {
                if let service {
                    ServiceIcon(id: service.id, name: service.name, size: 14).accessibilityHidden(true)
                } else {
                    Image(systemName: "video.fill").font(NTheme.Fonts.symbol(11))
                }
                if isNamed { Text(L("Entrar", "Join")).nText(.label).fixedSize() }
            }
        } surface: { label, state in
            label
                .foregroundStyle(NTheme.textPrimary)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(paint.ink.mixed(with: NColorValue(white: 1), by: state.isPressed ? 0.24 : state.isHovered ? 0.14 : 0).color, in: Capsule())
                .contentShape(Capsule())
                .focusRing(state.isFocused, in: Capsule())
                .nAnimation(.press, value: state)
        }
        .accessibilityLabel(service.map { L("Entrar no \($0.name)", "Join on \($0.name)") } ?? L("Entrar na chamada", "Join the call"))
    }
}

private struct FootButton: View {
    let symbol: String
    let label: String
    let paint: EventPaint
    let action: @MainActor () -> Void

    var body: some View {
        StatefulButton(action: action) {
            Image(systemName: symbol).font(NTheme.Fonts.symbol(11, weight: .medium))
        } surface: { label, state in
            label
                .foregroundStyle(paint.ink.color)
                .frame(width: 28, height: 28)
                .background(paint.ink.withOpacity(state.isPressed ? 0.26 : state.isHovered ? 0.18 : 0.1).color, in: Circle())
                .contentShape(Circle())
                .focusRing(state.isFocused, in: Circle())
        }
        .nTooltip(label)
        .accessibilityLabel(label)
    }
}

/// Who hosts a call, from its address.
nonisolated struct CallService: Hashable, Sendable {
    var id: String
    var name: String

    static func of(_ url: URL) -> CallService? {
        guard let host = url.host()?.lowercased() else { return nil }
        func isOn(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if isOn("meet.google.com") { return CallService(id: "google-meet", name: "Google Meet") }
        if isOn("zoom.us") || isOn("zoom.com") { return CallService(id: "zoom", name: "Zoom") }
        if isOn("teams.microsoft.com") || isOn("teams.live.com") { return CallService(id: "teams", name: "Teams") }
        if isOn("slack.com") { return CallService(id: "slack", name: "Slack") }
        if isOn("discord.com") || isOn("discord.gg") { return CallService(id: "discord", name: "Discord") }
        return nil
    }
}

// MARK: - Coming in

/// How far each notch has come out of the line, for the view inside.
private struct Dropping: ViewModifier {
    @Environment(\.nEntrance) private var entrance
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    let isDrawn: Bool
    let order: Int
    let count: Int

    func body(content: Content) -> some View {
        content
            .environment(\.nDrop, entrance.map { Entrance.part($0, order: order, count: count) } ?? (isDrawn || reduceMotion ? 1 : 0))
            .opacity(entrance != nil || isDrawn ? 1 : 0)
            .animation(animation, value: isDrawn)
    }

    private var animation: Animation {
        reduceMotion ? NMotion.fade : NMotion.compact.animation().delay(0.06 + Double(min(order, 5)) * 0.035)
    }
}

/// Moments of an entrance, for pictures of it.
nonisolated enum Entrance {
    /// How much of its own way item `order` has gone when the whole is at `progress`.
    static func part(_ progress: Double, order: Int, count: Int) -> CGFloat {
        let overlap = 0.5
        let length = 1 / (1 + overlap * Double(max(count - 1, 0)))
        return CGFloat(min(max((progress - Double(order) * overlap * length) / length, 0), 1))
    }
}

private nonisolated struct EntranceKey: EnvironmentKey {
    static let defaultValue: Double? = nil
}

private nonisolated struct DropKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

nonisolated extension EnvironmentValues {
    /// Freezes the way things come in, from 0 to 1. Only the design scenes use it.
    var nEntrance: Double? {
        get { self[EntranceKey.self] }
        set { self[EntranceKey.self] = newValue }
    }

    fileprivate var nDrop: CGFloat {
        get { self[DropKey.self] }
        set { self[DropKey.self] = newValue }
    }
}
