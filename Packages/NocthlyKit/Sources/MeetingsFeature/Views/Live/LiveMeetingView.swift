import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The meeting going on: what is said on the left, what matters now on the right, and a line to ask below.
struct LiveMeetingView: View {
    let model: MeetingsModel
    let live: LiveMeetingModel
    @Namespace private var images

    var body: some View {
        VStack(spacing: 0) {
            LiveHeader(model: model, live: live)
            ZStack {
                if live.shots.current != nil {
                    ShotViewer(shots: live.shots) { live.go(to: $0) }.transition(.floating)
                } else {
                    page.transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .nAnimation(.route, value: live.shots.place)
        .nAnimation(.route, value: live.warning)
        .nAnimation(.route, value: live.status)
        .fitsPanel(model.notch)
    }

    private var page: some View {
        VStack(spacing: 0) {
            LiveNotice(model: model, live: live)
            if live.rows.isEmpty, live.drafts.isEmpty {
                LiveWaiting(status: live.status).frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    TranscriptList(
                        rows: live.rows, drafts: live.drafts, endings: live.endings, tail: live.tail, destination: live.destination,
                        people: TranscriptPeople(model.settings.settings, voices: live.voices), shots: live.shots
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    LiveSide(model: model, live: live, images: images)
                        .frame(width: 244)
                        .padding(.leading, NTheme.Space.m)
                        .padding(.trailing, NTheme.Space.inset)
                }
                .padding(.top, NTheme.Space.xs)
                .transition(.opacity)
                if live.shots.place == .strip {
                    ShotStrip(shots: live.shots, namespace: images) { live.go(to: $0) }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, NTheme.Space.s)
                        .transition(.opacity)
                }
                AskLine(
                    notch: model.notch, model: live.ask, showsHistory: showsHistory, hasHistory: !live.history.isEmpty,
                    suggestion: L("O que perdi?", "What did I miss?")
                )
                .padding(.top, NTheme.Space.s)
            }
        }
    }

    private var showsHistory: Binding<Bool> {
        @Bindable var live = live
        return $live.showsHistory
    }
}

/// Where the meeting is, how it is called, its project, that it hears, for how long, and how to end it.
private struct LiveHeader: View {
    let model: MeetingsModel
    let live: LiveMeetingModel
    @State private var backID = UUID()

    var body: some View {
        NPanelHeader(model.notch) {
            NIconButton("chevron.left", label: backLabel, action: back)
                .keyboardShortcut("[", modifiers: .command)
            if live.service != nil || live.app != nil {
                CallMark(service: live.service, app: live.app, name: live.meeting.appName, size: 15)
            }
            EditableTitle(title: MeetingText.title(of: live.meeting), style: .label) { title in Task { await live.rename(title) } }
                // The pencil that shows under the pointer uses the space around the sign that comes next.
                .padding(.trailing, -14)
            NEventChip(
                live.meeting.event, beside: MeetingText.title(of: live.meeting), at: live.meeting.startedAt, in: model.services,
                calendar: model.clock.calendar, isCompact: true
            ) { event in Task { await live.link(to: event) } }
            NProjectChip(model.projects, selected: live.meeting.projectID, isCompact: true) { project in Task { await live.move(to: project) } }
        } trailing: {
            if live.status == .finishing {
                Text(L("Escrevendo o resumo", "Writing the summary")).nText(.label, NTheme.textSecondary).lineLimit(1).nShimmer()
                    .nHeaderEdge()
                    .transition(.opacity)
            } else {
                controls.nHeaderEdge().transition(.opacity)
            }
        }
        .padding(.horizontal, NTheme.Space.inset - 6)
        .onAppear { model.notch.setBack(id: backID, title: L("Reuniões", "Meetings"), action: back) }
        .onDisappear { model.notch.clearBack(id: backID) }
    }

    private var backLabel: String {
        live.shots.place == .folded ? L("Voltar para Reuniões", "Back to Meetings") : L("Voltar para a reunião", "Back to the meeting")
    }

    private func back() { if !live.shots.stepBack() { model.back() } }

    private var controls: some View {
        HStack(spacing: NTheme.Space.s + 2) {
            if live.isRunning, live.meeting.language != nil {
                LanguageChip(
                    selected: live.meeting.language, next: live.nextLanguage, isMain: model.settings.settings.meetings.engine.sendsAudio, isCompact: true
                ) { model.speak($0) }
            }
            // Its room goes to the language that is getting ready.
            if live.nextLanguage == nil { SourceWaveforms(levels: live.levels, isActive: live.isListening).transition(.opacity) }
            ElapsedTime(meeting: live.meeting, isRunning: live.isRunning, clock: model.clock).foregroundStyle(NTheme.textSecondary)
            if live.isRunning {
                NButton(L("Encerrar", "End"), kind: .danger, size: .small, isLoading: live.isStopping) { Task { await live.stop() } }
                    .fixedSize()
            }
        }
        .nAnimation(.control, value: live.nextLanguage == nil)
    }
}

/// What needs the person's attention. One at a time, the most serious first.
private struct LiveNotice: View {
    let model: MeetingsModel
    let live: LiveMeetingModel

    var body: some View {
        Group {
            if case .failed(let message) = live.status {
                failure(message)
            } else if let warning = live.warning {
                NBanner(
                    warning.message, kind: .warning, actionTitle: warning.permission == nil ? nil : L("Permitir", "Allow"),
                    action: { if let permission = warning.permission { Task { await model.services.permissionCenter.ask(permission) } } }
                )
            }
        }
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.top, NTheme.Space.xs)
        .transition(.opacity.combined(with: .offset(y: -8)))
    }

    @ViewBuilder
    private func failure(_ message: String) -> some View {
        if live.isRunning {
            NBanner(
                L("A escuta parou", "Listening stopped"), message: message, kind: .danger,
                actionTitle: live.isResuming ? L("Retomando…", "Resuming…") : L("Retomar", "Resume")
            ) { Task { await model.resume(live) } }
        } else {
            NBanner(
                L("O resumo ficou incompleto", "The summary is incomplete"), message: message, kind: .danger,
                actionTitle: live.isResuming ? L("Escrevendo…", "Writing…") : L("Tentar de novo", "Try again")
            ) { Task { await live.retrySummary() } }
        }
    }
}

/// Before the first words, and when there were none.
private struct LiveWaiting: View {
    let status: LiveMeeting.Status

    var body: some View {
        VStack(spacing: NTheme.Space.l) {
            picture
            VStack(spacing: NTheme.Space.xs) {
                Text(title).nText(.heading, NTheme.textPrimary).nShimmer(isPreparing).contentTransition(.opacity)
                if let detail { Text(detail).nText(.caption, NTheme.textSecondary) }
            }
            .multilineTextAlignment(.center)
        }
        .padding(.bottom, NTheme.Space.xl)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var picture: some View {
        if case .preparing(let progress?) = status {
            PercentRing(value: progress).transition(.scale(scale: 0.8).combined(with: .opacity))
        } else {
            NocthlyFace(mood: mood).frame(height: 34).foregroundStyle(NTheme.textPrimary).transition(.opacity)
        }
    }

    private var isPreparing: Bool { if case .preparing = status { true } else { false } }

    private var mood: NocthlyFace.Mood {
        switch status {
        case .preparing: .neutral
        case .listening: .listening
        case .finishing: .thinking
        case .failed: .error
        }
    }

    private var title: String {
        switch status {
        case .preparing(nil): L("Preparando", "Getting ready")
        case .preparing: L("Baixando o reconhecimento de fala", "Downloading speech recognition")
        case .listening: L("Ouvindo", "Listening")
        case .finishing: L("Encerrando", "Wrapping up")
        case .failed: L("Nada transcrito ainda", "Nothing transcribed yet")
        }
    }

    private var detail: String? {
        switch status {
        case .preparing(_?): L("Só na primeira vez", "Only the first time")
        case .finishing: L("Nada foi dito nesta reunião", "Nothing was said in this meeting")
        default: nil
        }
    }
}

/// How much of a download is here.
private struct PercentRing: View {
    let value: Double

    var body: some View {
        let value = min(max(value, 0), 1)
        let percent = Int((value * 100).rounded())
        ZStack {
            Circle().stroke(NTheme.line, lineWidth: 3)
            Circle().trim(from: 0, to: value).stroke(NTheme.textPrimary, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(percent)%").font(NTheme.Fonts.number(13)).foregroundStyle(NTheme.textPrimary).contentTransition(.numericText())
        }
        .frame(width: 60, height: 60)
        .nAnimation(.route, value: percent)
        .accessibilityElement()
        .accessibilityLabel(L("Progresso", "Progress"))
        .accessibilityValue("\(percent)%")
    }
}
