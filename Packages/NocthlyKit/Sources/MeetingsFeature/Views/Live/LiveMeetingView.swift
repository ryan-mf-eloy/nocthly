import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The meeting going on: what is said on the left, what matters on the right.
struct LiveMeetingView: View {
    let model: MeetingsModel
    let live: LiveMeetingModel
    @State private var openShot: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            LiveHeader(model: model, live: live)
            LiveNotices(model: model, live: live)
            HStack(alignment: .top, spacing: NTheme.Space.l) {
                LiveTranscript(live: live) { openShot = $0.id }.frame(maxWidth: .infinity, maxHeight: .infinity)
                Rectangle().fill(NTheme.line).frame(width: 1)
                LiveSidebar(model: model, live: live).frame(width: 288)
            }
            .frame(maxHeight: .infinity)
        }
        .overlay {
            ShotViewer(shots: live.shots, folder: live.folder, selection: $openShot, system: model.services.system) { live.go(to: $0) }
        }
        .nAnimation(.control, value: openShot)
        .nAnimation(.route, value: live.warning)
        .nAnimation(.route, value: live.status)
    }
}

private struct LiveHeader: View {
    let model: MeetingsModel
    let live: LiveMeetingModel

    var body: some View {
        ScreenHeader(gap: model.notch.notchSize.width) {
            BackButton { model.back() }
            EditableTitle(title: MeetingText.title(of: live.meeting)) { title in Task { await live.rename(title) } }
        } trailing: {
            if live.status == .finishing { finishing } else { controls }
        }
    }

    private var finishing: some View {
        HStack(spacing: NTheme.Space.s) {
            NSpinner(size: 14)
            Text(L("Escrevendo o resumo", "Writing the summary")).font(NTheme.Fonts.label).foregroundStyle(NTheme.textSecondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var controls: some View {
        SourceWaveforms(levels: live.levels, isActive: live.isListening)
        ElapsedTime(meeting: live.meeting, isRunning: live.isRunning, clock: model.clock).foregroundStyle(NTheme.textSecondary)
        if live.isListening {
            NIconButton("camera", label: L("Guardar imagem da tela", "Save an image of the screen"), isLoading: live.isTakingShot) {
                Task { await live.takeShot() }
            }
        }
        if live.isRunning {
            NButton(L("Encerrar", "End"), symbol: "stop.fill", kind: .danger, size: .small, isLoading: live.isStopping) {
                Task { await live.stop() }
            }
        }
    }
}

/// What needs the person's attention. One at a time, the most serious first.
private struct LiveNotices: View {
    let model: MeetingsModel
    let live: LiveMeetingModel
    @State private var isNameHintClosed = false

    var body: some View {
        if case .failed(let message) = live.status {
            failure(message).transition(.opacity)
        } else if let warning = live.warning {
            NBanner(
                warning.message, kind: .warning, actionTitle: warning.permission == nil ? nil : L("Abrir Ajustes", "Open Settings"),
                action: { if let permission = warning.permission { Task { await live.openSettings(for: permission) } } }
            )
            .transition(.opacity)
        } else if isMissingName, !isNameHintClosed {
            NBanner(
                L("Diga seu nome para saber quando chamarem você", "Add your name to know when someone calls you"),
                actionTitle: L("Abrir Ajustes", "Open Settings"), action: { model.notch.send(.open(.settings(.meetings))) },
                onClose: { isNameHintClosed = true }
            )
            .transition(.opacity)
        }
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

    private var isMissingName: Bool {
        let settings = model.settings.settings
        return live.isRunning && settings.meetings.answersWhenCalled
            && settings.general.userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private struct LiveTranscript: View {
    let live: LiveMeetingModel
    let onOpenShot: @MainActor (MeetingShot) -> Void

    var body: some View {
        if live.rows.isEmpty, live.drafts.isEmpty {
            waiting.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            TranscriptList(
                rows: live.rows, drafts: live.drafts, tail: live.tail, destination: live.destination, folder: live.folder, onOpenShot: onOpenShot
            )
        }
    }

    @ViewBuilder
    private var waiting: some View {
        switch live.status {
        case .preparing(let progress): PreparingView(progress: progress)
        case .listening:
            LiveMessage(
                mood: .listening, title: L("Ouvindo", "Listening"),
                message: L("O que for dito aparece aqui em instantes.", "What is said shows up here in moments.")
            )
        case .finishing:
            LiveMessage(mood: .thinking, title: L("Encerrando", "Wrapping up"), message: L("Nada foi dito nesta reunião.", "Nothing was said in this meeting."))
        case .failed:
            LiveMessage(mood: .error, title: L("Nada transcrito ainda", "Nothing transcribed yet"), message: nil)
        }
    }
}

private struct LiveMessage: View {
    let mood: NocthlyFace.Mood
    let title: String
    let message: String?

    var body: some View {
        VStack(spacing: NTheme.Space.l) {
            NocthlyFace(mood: mood).frame(height: 40).foregroundStyle(NTheme.textPrimary)
            VStack(spacing: NTheme.Space.xs) {
                Text(title).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
                if let message { Text(message).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary) }
            }
            .multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The first meeting in a language downloads what recognises it.
private struct PreparingView: View {
    let progress: Double?

    var body: some View {
        VStack(spacing: NTheme.Space.l) {
            NocthlyFace(mood: .neutral).frame(height: 40).foregroundStyle(NTheme.textPrimary)
            VStack(spacing: NTheme.Space.xs) {
                Text(title).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
                Text(message).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary)
                    .contentTransition(.numericText())
            }
            NProgressBar(value: progress, label: title).frame(width: 220)
        }
        .nAnimation(.control, value: progress)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        progress == nil ? L("Preparando a escuta", "Getting ready to listen") : L("Baixando o modelo de transcrição", "Downloading the transcription model")
    }

    private var message: String {
        guard let progress else { return L("Leva alguns segundos.", "It takes a few seconds.") }
        let percent = Int((min(max(progress, 0), 1) * 100).rounded())
        return L("\(percent)%. Só na primeira vez.", "\(percent)%. Only the first time.")
    }
}
