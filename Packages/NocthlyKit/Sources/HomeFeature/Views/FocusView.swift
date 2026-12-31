import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What is running or comes next, as an object with a number of its own.
struct FocusView: View {
    let model: HomeModel

    var body: some View {
        // "in 18 min" has to stay true while the panel is open.
        TimelineView(.everyMinute) { context in
            let focus = model.focus(at: context.date)
            ZStack(alignment: .topLeading) {
                FocusContent(focus: focus, model: model, time: HomeTime(now: model.now(context.date)))
                    .id(focus.id)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .nAnimation(.route, value: focus.id)
        }
    }
}

private struct FocusContent: View {
    let focus: HomeFocus
    let model: HomeModel
    let time: HomeTime

    var body: some View {
        switch focus {
        case .approval(let request, let conversation):
            ApprovalFocus(request: request, mark: model.approvalMark) { model.open(.assistant(conversation: conversation)) }
        case .meeting(let live):
            MeetingFocus(live: live, model: model)
        case .recording(let start):
            RecordingFocus(start: start, model: model)
        case .working(let conversation, let label):
            FocusObject(title: L("Trabalhando", "Working"), action: { model.open(.assistant(conversation: conversation)) }) {
                NSpinner(size: 26).frame(height: 40)
            } detail: {
                Text(label).nText(.body, NTheme.textSecondary).lineLimit(1).nShimmer()
            }
        case .event(let event):
            EventFocus(event: event, model: model, time: time)
        case .agenda(let agenda):
            AgendaFocus(agenda: agenda, model: model)
        }
    }
}

/// A number or a mark, its name beside it, and at most one button. The object opens where it lives.
private struct FocusObject<Mark: View, Detail: View, Control: View>: View {
    let title: String
    var action: (@MainActor () -> Void)?
    @ViewBuilder let mark: () -> Mark
    @ViewBuilder let detail: () -> Detail
    @ViewBuilder let control: () -> Control

    init(
        title: String, action: (@MainActor () -> Void)? = nil, @ViewBuilder mark: @escaping () -> Mark,
        @ViewBuilder detail: @escaping () -> Detail, @ViewBuilder control: @escaping () -> Control = { EmptyView() }
    ) {
        self.title = title
        self.action = action
        self.mark = mark
        self.detail = detail
        self.control = control
    }

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.m) {
            if let action {
                Button(action: action) { object }.buttonStyle(FocusStyle())
            } else {
                object
            }
            control().padding(.top, 3).fixedSize()
        }
    }

    private var object: some View {
        HStack(alignment: .top, spacing: NTheme.Space.l) {
            mark().fixedSize()
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                Text(title).nText(.title, NTheme.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                detail()
            }
            .padding(.top, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 60, alignment: .top)
        .contentShape(Rectangle())
    }
}

/// The same answer to the pointer as a row of a list.
private struct FocusStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FocusSurface(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct FocusSurface<Label: View>: View {
    let label: Label
    let isPressed: Bool
    @State private var isHovered = false

    var body: some View {
        label
            .background {
                RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous)
                    .fill(NTheme.textPrimary.opacity(isHovered ? 0.07 : 0))
                    .padding(.horizontal, -NTheme.Space.m)
                    .padding(.vertical, -NTheme.Space.xs)
            }
            .opacity(isPressed ? 0.7 : 1)
            .onHover { isHovered = $0 }
            .nAnimation(.press, value: isHovered)
    }
}

/// A number in the largest size, with what it means below.
private struct HeroNumber<Below: View>: View {
    let digits: String
    var half: String?
    @ViewBuilder let below: () -> Below

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(digits).nText(.hero, NTheme.textPrimary).monospacedDigit().contentTransition(.numericText())
                if let half { Text(half).nText(.caption, NTheme.textSecondary) }
            }
            .frame(height: 38)
            below().nText(.caption, NTheme.textSecondary).frame(minHeight: 14)
        }
    }
}

private struct EventFocus: View {
    let event: CalendarEvent
    let model: HomeModel
    let time: HomeTime

    var body: some View {
        let hour = time.hour(of: event.start)
        FocusObject(title: event.title, action: { model.open(.meetings(meeting: nil)) }) {
            HeroNumber(digits: hour.digits, half: hour.half) { Text(time.wait(for: event)).contentTransition(.numericText()) }
        } detail: {
            if let failure = NReply.failure(of: event, in: model.services) {
                Text(failure).nText(.caption, NTheme.warning).lineLimit(2).multilineTextAlignment(.leading)
            } else if !event.attendees.isEmpty {
                NAvatarStack(event.attendees, limit: 3)
            }
        } control: {
            let link = event.joinURL.flatMap { LinkPolicy.allows($0) ? $0 : nil }
            HStack(alignment: .top, spacing: NTheme.Space.s) {
                NEventTrail(event, in: model.services, notch: model.notch, calendar: time.calendar)
                if link != nil || event.isInvitation {
                    VStack(alignment: .trailing, spacing: NTheme.Space.m) {
                        if let link { join(link) }
                        NReply(event, in: model.services)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func join(_ link: URL) -> some View {
        let service = CallService(link: link)
        return NButton(
            L("Entrar", "Join"), symbol: service == nil ? "video.fill" : nil, service: service?.id,
            kind: time.isJoinable(event) ? .primary : .secondary
        ) { model.join(link) }
            .accessibilityHint([event.title, service?.name].compactMap(\.self).joined(separator: ", "))
    }
}

private struct MeetingFocus: View {
    let live: LiveMeeting
    let model: HomeModel

    var body: some View {
        FocusObject(title: live.record.meeting.title, action: { model.open(.meetings(meeting: live.record.meeting.id)) }) {
            mark
        } detail: {
            if let problem {
                Text(problem).nText(.caption, isFailed ? NTheme.danger : NTheme.warning).lineLimit(2).multilineTextAlignment(.leading)
            } else if live.status == .listening {
                if !live.record.meeting.attendees.isEmpty { NAvatarStack(live.record.meeting.attendees) }
            } else {
                Text(live.status == .finishing ? L("Escrevendo o resumo", "Writing the summary") : L("Preparando", "Getting ready"))
                    .nText(.body, NTheme.textSecondary).nShimmer()
            }
        }
    }

    @ViewBuilder private var mark: some View {
        switch live.status {
        case .listening:
            ElapsedNumber(start: live.record.meeting.startedAt, model: model) {
                MeetingLevel(model: model).frame(height: 14)
            }
        case .preparing, .finishing:
            NSpinner(size: 26, color: NTheme.accentText).frame(height: 40)
        case .failed:
            Image(systemName: "exclamationmark.triangle").font(NTheme.Fonts.symbol(24)).foregroundStyle(NTheme.danger)
                .frame(height: 40).accessibilityHidden(true)
        }
    }

    private var isFailed: Bool { if case .failed = live.status { true } else { false } }

    private var problem: String? {
        if case .failed(let message) = live.status { return message }
        return live.warning?.message
    }
}

/// On its own, because the level changes many times a second.
private struct MeetingLevel: View {
    let model: HomeModel

    var body: some View { Waveform(level: model.meetingLevel, color: NTheme.accentText) }
}

private struct RecordingFocus: View {
    let start: Date
    let model: HomeModel

    var body: some View {
        FocusObject(title: L("Gravando a tela", "Recording the screen")) {
            ElapsedNumber(start: start, model: model) {
                NStatusDot(NTheme.danger, isLive: true, label: L("Gravando", "Recording"))
            }
        } detail: {
            EmptyView()
        } control: {
            NButton(L("Parar", "Stop"), symbol: "stop.fill", kind: .primary) { model.stopRecording() }
                .accessibilityLabel(L("Parar a gravação da tela", "Stop recording the screen"))
        }
    }
}

/// Counts up, once a second, and only while it is on screen.
private struct ElapsedNumber<Below: View>: View {
    let start: Date
    let model: HomeModel
    @ViewBuilder let below: () -> Below

    var body: some View {
        TimelineView(.periodic(from: start, by: 1)) { context in
            let elapsed = HomeTime(now: model.now(context.date)).elapsed(since: start)
            HeroNumber(digits: elapsed, below: below).nAnimation(.control, value: elapsed)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

private struct ApprovalFocus: View {
    let request: ApprovalRequest
    let mark: String?
    let onOpen: @MainActor () -> Void

    var body: some View {
        FocusObject(title: request.tool.title, action: onOpen) {
            ServiceIcon(id: mark, name: request.destination, size: 32).frame(height: 40)
        } detail: {
            // The mark goes with the name of its service.
            HStack(spacing: NTheme.Space.xs) {
                if !request.destination.isEmpty {
                    Text(request.destination).foregroundStyle(NTheme.textSecondary).lineLimit(1).layoutPriority(1)
                    if let account = request.account {
                        Text(account).foregroundStyle(NTheme.textTertiary).lineLimit(1).truncationMode(.middle)
                    }
                    Text("·").foregroundStyle(NTheme.textTertiary).accessibilityHidden(true)
                }
                Text(L("Esperando você", "Waiting for you")).foregroundStyle(NTheme.warning).fixedSize()
            }
            .nText(.caption)
        } control: {
            NButton(L("Ver", "Review"), kind: .primary, action: onOpen)
        }
    }
}

private struct AgendaFocus: View {
    let agenda: HomeAgenda
    let model: HomeModel

    var body: some View {
        switch agenda {
        case .loading:
            Color.clear
        case .events:
            if let project = model.desk.current {
                // Free would be a promise: what belongs to the other projects is not here.
                HeroNumber(digits: L("Nada", "Nothing")) {
                    Text(L("em \(project.name) hoje e amanhã", "in \(project.name) today or tomorrow")).lineLimit(1)
                }
            } else {
                HeroNumber(digits: L("Livre", "Free")) { Text(L("hoje e amanhã", "today and tomorrow")) }
            }
        case .needsPermission(let canAsk):
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                NButton(L("Mostrar minha agenda", "Show my calendar"), symbol: "calendar", kind: .secondary) {
                    Task { await model.allowCalendar(canAsk: canAsk) }
                }
                if !canAsk {
                    Text(L("O acesso está desligado nos Ajustes do Sistema", "Access is off in System Settings")).nText(.caption, NTheme.textTertiary)
                }
            }
        case .failed:
            Unavailable(L("Calendário indisponível", "Calendar unavailable")) { await model.loadAgenda() }
        }
    }
}
