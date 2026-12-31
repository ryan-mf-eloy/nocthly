import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The middle row: what is running, and what comes next.
struct CardRow: View {
    let model: HomeModel
    let onFailure: @MainActor (any Error) -> Void

    static let height: CGFloat = 60

    var body: some View {
        // "in 18 min" has to stay true while the panel is open.
        TimelineView(.everyMinute) { context in
            let cards = model.cards(at: context.date)
            HStack(spacing: NTheme.Space.s) {
                ForEach(cards) { card in
                    HomeCardView(
                        card: card, model: model, time: HomeTime(now: model.now(context.date)), isAlone: cards.count == 1,
                        onFailure: onFailure
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
            }
            .nAnimation(.route, value: cards.map(\.id))
        }
        .frame(height: Self.height)
    }
}

private struct HomeCardView: View {
    let card: HomeCard
    let model: HomeModel
    let time: HomeTime
    /// With the whole row, there is room for a second button.
    let isAlone: Bool
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        switch card {
        case .approval(let request, let conversation):
            ApprovalCard(request: request) { model.open(.assistant(conversation: conversation)) }
        case .meeting(let live):
            MeetingCard(live: live, model: model)
        case .recording(let start):
            RecordingCard(start: start, model: model, onFailure: onFailure)
        case .working(let conversation, let label):
            CardSurface(tint: NTheme.accent) {
                NRow(L("Assistente trabalhando", "Assistant at work"), subtitle: label) {
                    model.open(.assistant(conversation: conversation))
                } leading: {
                    NSpinner(size: 16, color: NTheme.accentText).frame(width: 28)
                } trailing: {
                    Chevron()
                }
            }
        case .event(let event):
            EventCard(event: event, model: model, time: time, isAlone: isAlone)
        case .agenda(let agenda):
            AgendaCard(agenda: agenda, model: model)
        }
    }
}

/// The shared surface: a wash of the subject's colour, as tall as the row.
private struct CardSurface<Content: View>: View {
    var tint: Color?
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: CardRow.height, maxHeight: CardRow.height)
            .background(tint?.opacity(0.14) ?? NTheme.surface, in: shape)
            .clipShape(shape)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }
}

private struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(NTheme.textTertiary)
            .accessibilityHidden(true)
    }
}

private struct ApprovalCard: View {
    let request: ApprovalRequest
    let onOpen: @MainActor () -> Void

    var body: some View {
        CardSurface(tint: NTheme.warning) {
            NRow(
                L("Esperando sua aprovação", "Waiting for your approval"), subtitle: "\(request.destination): \(request.tool.title)",
                action: onOpen
            ) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(NTheme.warning)
                    .frame(width: 28)
                    .accessibilityHidden(true)
            } trailing: {
                Chevron()
            }
        }
    }
}

private struct MeetingCard: View {
    let live: LiveMeeting
    let model: HomeModel

    var body: some View {
        CardSurface(tint: tint) {
            NRow(live.record.meeting.title, subtitle: status) {
                model.open(.meetings(meeting: live.record.meeting.id))
            } leading: {
                MeetingLevel(model: model, color: tint).frame(width: 28, height: 20)
            } trailing: {
                HStack(spacing: NTheme.Space.s) {
                    if case .listening = live.status { ElapsedTime(start: live.record.meeting.startedAt, model: model) }
                    Chevron()
                }
            }
        }
    }

    private var tint: Color {
        if case .failed = live.status { return NTheme.danger }
        return NTheme.accentText
    }

    private var status: String {
        if let warning = live.warning { return warning.message }
        return switch live.status {
        case .preparing: L("Preparando a transcrição", "Preparing the transcript")
        case .listening: L("Ouvindo e anotando", "Listening and taking notes")
        case .finishing: L("Escrevendo o resumo", "Writing the summary")
        case .failed(let message): message
        }
    }
}

/// On its own, because the level changes many times a second.
private struct MeetingLevel: View {
    let model: HomeModel
    let color: Color

    var body: some View { Waveform(level: model.meetingLevel, color: color) }
}

private struct RecordingCard: View {
    let start: Date
    let model: HomeModel
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        CardSurface(tint: NTheme.danger) {
            NRow(L("Gravando", "Recording"), action: nil) {
                Circle().fill(NTheme.danger).frame(width: 10, height: 10).frame(width: 28).accessibilityHidden(true)
            } trailing: {
                HStack(spacing: NTheme.Space.m) {
                    ElapsedTime(start: start, model: model)
                    NButton(L("Parar", "Stop"), symbol: "stop.fill", size: .small, isLoading: model.isStoppingRecording) {
                        Task { do { try await model.stopRecording() } catch { onFailure(error) } }
                    }
                    .accessibilityLabel(L("Parar a gravação da tela", "Stop recording the screen"))
                }
                // The time and the button are never the ones to give way.
                .fixedSize()
            }
        }
    }
}

/// Counts up, once a second, and only while it is on screen.
private struct ElapsedTime: View {
    let start: Date
    let model: HomeModel

    var body: some View {
        TimelineView(.periodic(from: start, by: 1)) { context in
            Text(HomeTime(now: model.now(context.date)).elapsed(since: start))
                .font(NTheme.Fonts.number(12))
                .foregroundStyle(NTheme.textPrimary)
        }
        .accessibilityAddTraits(.updatesFrequently)
    }
}

private struct EventCard: View {
    let event: CalendarEvent
    let model: HomeModel
    let time: HomeTime
    let isAlone: Bool

    var body: some View {
        let tint = Color.readable(hex: event.colorHex)
        CardSurface(tint: tint) {
            NRow(event.title, subtitle: subtitle, action: nil) {
                Capsule().fill(tint).frame(width: 3, height: 32).padding(.leading, 2).accessibilityHidden(true)
            } trailing: {
                HStack(spacing: NTheme.Space.s) { buttons }
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        let isJoinable = time.isJoinable(event)
        if isAlone, canAssist {
            NButton(L("Acompanhar", "Assist"), symbol: "waveform", kind: .ghost, size: .small) {
                model.open(.meetings(meeting: nil))
            }
            .accessibilityHint(L("Abre a tela de reuniões para começar", "Opens the meetings screen to start"))
        }
        if let link, isAlone || isJoinable {
            NButton(L("Entrar", "Join"), symbol: "video.fill", kind: isJoinable ? .primary : .secondary, size: .small) {
                model.join(link)
            }
            .accessibilityHint(event.title)
        }
    }

    private var link: URL? { event.joinURL.flatMap { LinkPolicy.allows($0) ? $0 : nil } }

    /// A dentist appointment has nobody to transcribe.
    private var canAssist: Bool { model.live == nil && (link != nil || !event.attendees.isEmpty) }

    private var subtitle: String {
        let shown = event.attendees.prefix(2).joined(separator: ", ")
        let people = event.attendees.count > 2 ? "\(shown) +\(event.attendees.count - 2)" : shown
        return [time.summary(of: event), isAlone ? people : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct AgendaCard: View {
    let agenda: HomeAgenda
    let model: HomeModel

    var body: some View {
        CardSurface {
            switch agenda {
            case .loading:
                Color.clear
            case .events:
                NRow(L("Agenda livre hoje e amanhã", "Nothing on your calendar today or tomorrow"), action: nil) { icon("calendar") }
            case .needsPermission(let canAsk):
                NRow(
                    L("Veja aqui sua próxima reunião", "See your next meeting here"),
                    subtitle: canAsk
                        ? L("Ela vem do Calendário deste Mac.", "It comes from Calendar on this Mac.")
                        : L("O acesso ao calendário está desligado.", "Calendar access is off."),
                    action: nil
                ) {
                    icon("calendar")
                } trailing: {
                    NButton(
                        canAsk ? L("Permitir", "Allow") : L("Abrir Ajustes do Sistema", "Open System Settings"), size: .small
                    ) { Task { await model.allowCalendar(canAsk: canAsk) } }
                }
            case .failed:
                NRow(L("Não foi possível ler o calendário", "The calendar could not be read"), action: nil) {
                    icon("exclamationmark.triangle")
                } trailing: {
                    NButton(L("Tentar de novo", "Try again"), size: .small) { Task { await model.loadAgenda() } }
                }
            }
        }
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(NTheme.textSecondary)
            .frame(width: 28)
            .accessibilityHidden(true)
    }
}
