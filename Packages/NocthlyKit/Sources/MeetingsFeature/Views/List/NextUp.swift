import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The subject of the screen: the meeting going on, a call that was noticed or the next event, large and with what can
/// be done about it.
struct NextUp: View {
    let model: MeetingsModel
    let list: MeetingListModel

    var body: some View {
        // "In 5 min" has to stay true while the screen is open.
        TimelineView(.everyMinute) { _ in
            VStack(alignment: .leading, spacing: NTheme.Space.l) {
                lead
                if model.live == nil, let day = list.day, day.events.count > 1 { DayLineView(model: model, list: list, day: day) }
            }
            .padding(.top, NTheme.Space.m)
            .padding(.bottom, NTheme.Space.m)
        }
        .nAnimation(.route, value: list.detected)
        .nAnimation(.route, value: model.live?.meetingID)
    }

    @ViewBuilder
    private var lead: some View {
        let event = list.subject(of: list.day)
        if let live = model.live {
            LiveLead(model: model, live: live).transition(.opacity)
        } else if let call = list.detected, !list.hasPicked {
            CallLead(request: MeetingStartRequest(call), call: call.call) { model.ask(MeetingStartRequest(call)) }.transition(.opacity.combined(with: .offset(y: -8)))
        } else if let event {
            EventLead(model: model, event: event, call: list.detected?.call)
        } else if list.needsCalendar {
            CalendarOffer(list: list)
        }
    }
}

/// A large mark or number, the name of the thing, one line about it and its buttons.
struct Lead<Mark: View, Detail: View, Actions: View>: View {
    let title: String
    @ViewBuilder let mark: () -> Mark
    @ViewBuilder let detail: () -> Detail
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: NTheme.Space.l) {
            mark().fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                Text(title).nText(.heading, NTheme.textPrimary).lineLimit(1).minimumScaleFactor(0.85)
                    .contentTransition(.opacity)
                HStack(spacing: NTheme.Space.s) { detail() }.nText(.caption, NTheme.textSecondary).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack(spacing: NTheme.Space.xs) { actions() }.fixedSize()
        }
        .frame(minHeight: 46)
    }
}

private struct LiveLead: View {
    let model: MeetingsModel
    let live: LiveMeetingModel

    var body: some View {
        Lead(title: MeetingText.title(of: live.meeting)) {
            ElapsedTime(meeting: live.meeting, isRunning: live.isRunning, clock: model.clock, style: .hero)
        } detail: {
            if live.status == .finishing {
                Text(L("Escrevendo o resumo", "Writing the summary")).nShimmer()
            } else {
                SourceWaveforms(levels: live.levels, isActive: live.isListening, height: 12)
                Text(state)
            }
            // The header already names the one in use.
            if let project = model.projects.project(live.meeting.projectID), project != model.projects.current {
                NProjectMark(project, size: 10)
                Text(project.name)
            }
        } actions: {
            NButton(L("Abrir", "Open"), kind: .primary) { model.open(live.meetingID) }
        }
    }

    private var state: String {
        switch live.status {
        case .preparing: L("preparando", "getting ready")
        case .listening: L("ouvindo", "listening")
        case .failed: live.isRunning ? L("a escuta parou", "listening stopped") : L("falta o resumo", "the summary is missing")
        case .finishing: ""
        }
    }
}

private struct CallLead: View {
    let request: MeetingStartRequest
    let call: DetectedMeeting
    let onAssist: @MainActor () -> Void

    var body: some View {
        Lead(title: request.title) {
            CallMark(service: CallService.id(of: call), app: call.bundleID, name: call.appName, size: 34)
        } detail: {
            NStatusDot(NTheme.accent, isLive: true, label: L("Chamada em andamento", "Call going on"))
            Text(call.appName.isEmpty ? L("chamada aberta agora", "call open now") : L("no \(call.appName) agora", "on \(call.appName) now"))
        } actions: {
            NButton(L("Acompanhar", "Assist"), symbol: "waveform", kind: .primary, action: onAssist)
        }
    }
}

struct EventLead: View {
    let model: MeetingsModel
    let event: CalendarEvent
    let call: DetectedMeeting?
    /// Its day and hours, where it is not simply the next one.
    var moment: String?

    private var isClose: Bool { EventMoment(event, at: model.clock.now()) != .later }
    private var isOver: Bool { event.end <= model.clock.now() }

    var body: some View {
        Lead(title: event.title.isEmpty ? L("Sem título", "Untitled") : event.title) {
            if event.isAllDay {
                Text(event.start.formatted(.dateTime.day())).nText(.hero, NTheme.textPrimary).monospacedDigit()
            } else {
                HeroTime(date: event.start, clock: model.clock)
            }
        } detail: {
            if let moment {
                Text(moment)
            } else if let wait = MeetingText.wait(for: event, clock: model.clock) { Text(wait).contentTransition(.numericText()) }
            if let failure = NReply.failure(of: event, in: model.services) {
                Text(failure).foregroundStyle(NTheme.warning).nTooltip(failure)
            } else if !event.attendees.isEmpty { NAvatarStack(event.attendees, side: 16, limit: 5) }
        } actions: {
            NEventTrail(event, in: model.services, notch: model.notch, calendar: model.clock.calendar)
            if event.isInvitation, !isOver { NReply(event, in: model.services).id(event.id).padding(.trailing, NTheme.Space.s) }
            if isClose, event.isMeeting {
                NButton(L("Acompanhar", "Assist"), symbol: "waveform", kind: event.joinURL == nil ? .primary : .secondary) {
                    model.ask(MeetingStartRequest(call: call, event: event))
                }
            }
            if let url = event.joinURL, !isOver {
                let service = CallService.id(of: event)
                NButton(L("Entrar", "Join"), symbol: service == nil ? "video.fill" : nil, service: service, kind: isClose ? .primary : .secondary) {
                    model.services.system.open(url)
                }
            }
        }
        .nAnimation(.control, value: event.id)
    }
}

/// An hour as the largest thing on the screen, with AM and PM out of the way.
struct HeroTime: View {
    let date: Date
    let clock: MeetingsClock

    var body: some View {
        let (digits, period) = MeetingText.timeParts(date, clock: clock)
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(digits).nText(.hero, NTheme.textPrimary).monospacedDigit().contentTransition(.numericText())
            if !period.isEmpty { Text(period).nText(.caption, NTheme.textSecondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The mark of the service of a call, or else the icon of the app it is in. A camera when neither is known.
struct CallMark: View {
    let service: String?
    let app: String?
    let name: String
    let size: CGFloat

    var body: some View {
        if let service {
            ServiceIcon(id: service, name: name, size: size)
        } else if let app {
            NAppIcon(app, name: name, size: size)
        } else {
            Image(systemName: "video.fill").font(NTheme.Fonts.symbol(size * 0.62)).foregroundStyle(NTheme.textSecondary)
                .frame(width: size, height: size)
                .accessibilityLabel(name)
        }
    }
}

/// The rest of the day: events hang from a line of time like small notches. Clicking one brings it to the top.
private struct DayLineView: View {
    let model: MeetingsModel
    let list: MeetingListModel
    let day: AgendaDay

    private static let height: CGFloat = 40

    var body: some View {
        GeometryReader { proxy in
            let now = model.clock.now()
            let line = DayLine(events: day.events, now: now, isToday: model.clock.calendar.isDate(day.id, inSameDayAs: now), width: proxy.size.width)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(NTheme.line).frame(height: 1)
                if let now = line.now {
                    Capsule().fill(NTheme.textPrimary).frame(width: max(now, 6), height: 2).offset(y: -0.5)
                        .accessibilityHidden(true)
                }
                ForEach(line.slots) { slot in
                    HangingEvent(event: slot.event, width: slot.width, isSelected: slot.event == list.subject(of: day), clock: model.clock) {
                        list.pick(slot.event)
                    }
                    .offset(x: slot.x)
                }
            }
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Eventos do dia", "Events of the day"))
    }
}

private struct HangingEvent: View {
    let event: CalendarEvent
    let width: CGFloat
    let isSelected: Bool
    let clock: MeetingsClock
    let action: @MainActor () -> Void

    var body: some View {
        QuietButton(action: action) { isHovered in
            VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                notch(isHovered: isHovered).frame(width: width, height: isSelected ? 18 : 14)
                Text(MeetingText.timeParts(event.start, clock: clock).digits)
                    .font(NTheme.Fonts.number(11, weight: .regular))
                    .foregroundStyle(isSelected || isHovered ? NTheme.textPrimary : NTheme.textTertiary)
                    .padding(.leading, 3)
                    .fixedSize()
            }
            .frame(width: width, height: 40, alignment: .topLeading)
        }
        .nTooltip(event.title)
        .nAnimation(.control, value: isSelected)
        .accessibilityLabel("\(event.title), \(MeetingText.time(event.start, clock: clock))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Only a line around it while nobody said whether the person goes.
    @ViewBuilder
    private func notch(isHovered: Bool) -> some View {
        let shape = NotchShape(topRadius: 3, bottomRadius: 7)
        let color = Color.readable(hex: event.colorHex).opacity(isSelected ? 1 : isHovered ? 0.7 : 0.4)
        if event.isUnanswered {
            shape.fill(color.opacity(0.2)).overlay { shape.stroke(color, style: StrokeStyle(lineWidth: 1, dash: [2, 2])) }
        } else {
            shape.fill(color)
        }
    }
}
