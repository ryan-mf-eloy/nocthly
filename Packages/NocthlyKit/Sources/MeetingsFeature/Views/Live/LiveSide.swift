import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Only what matters now: what to say, then what was agreed so far, and the images at the bottom.
struct LiveSide: View {
    let model: MeetingsModel
    let live: LiveMeetingModel
    let images: Namespace.ID

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            ZStack(alignment: .topLeading) {
                if live.showsHistory {
                    AnswerHistory(items: live.history, actions: actions) { live.showsHistory = false }.transition(.opacity)
                } else if live.focus == nil, live.found.isEmpty {
                    calm.transition(.opacity)
                } else {
                    now.transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ShotCorner(live: live, images: images)
        }
        .nAnimation(.route, value: live.focus?.id)
        .nAnimation(.route, value: live.found.isEmpty)
        .nAnimation(.control, value: live.showsHistory)
    }

    private var actions: AnswerActions {
        AnswerActions(
            duration: nil, onMoment: { live.go(to: $0) }, onOpen: { model.services.system.open($0) }, onCopy: { live.copy($0) },
            onContinue: { model.continueInAssistant($0, about: live.meeting) }
        )
    }

    private var now: some View {
        ScrollViewReader { proxy in
            NScroll {
                VStack(alignment: .leading, spacing: NTheme.Space.l) {
                    if let focus = live.focus {
                        focused(focus).id(focus.id).transition(.opacity.combined(with: .offset(y: -10)))
                        if !live.found.isEmpty { NDivider() }
                    }
                    if !live.found.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            NSectionHeader(L("Até agora", "So far"))
                            FindingList(
                                findings: live.found, model: live.insights, meetingTitle: MeetingText.title(of: live.meeting),
                                people: TranscriptPeople(model.settings.settings, voices: live.voices), onMoment: { live.go(to: $0) }
                            )
                        }
                    }
                }
                .padding(.bottom, NTheme.Space.s)
            }
            .onChange(of: live.focus?.id) { _, id in if let id { proxy.scrollTo(id, anchor: .top) } }
        }
    }

    @ViewBuilder
    private func focused(_ focus: LiveMeetingModel.Focus) -> some View {
        let dismiss: @MainActor () -> Void = { Task { await live.dismissFocus() } }
        switch focus {
        case .call(let call): SuggestedAnswer(call: call, actions: actions, onDismiss: dismiss)
        case .exchange(let exchange):
            ExchangeAnswer(exchange: exchange, actions: actions, onRetry: { live.ask.retry(exchange.id) }, onDismiss: dismiss)
        }
    }

    /// Nobody asked anything yet.
    private var calm: some View {
        VStack(spacing: NTheme.Space.m) {
            NocthlyFace(mood: live.isListening ? .listening : .neutral).frame(height: 24).foregroundStyle(NTheme.textTertiary)
                .accessibilityLabel(live.isListening ? L("Ouvindo", "Listening") : "")
            if !model.settings.settings.meetings.liveInsights {
                Text(L("Decisões e tarefas ao vivo estão desligadas nos Ajustes", "Live decisions and tasks are off in Settings"))
                    .nText(.caption, NTheme.textTertiary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The images that take themselves: the last ones as a stack, how many there are and what is happening. The rest is
/// behind the "…".
private struct ShotCorner: View {
    let live: LiveMeetingModel
    let images: Namespace.ID

    var body: some View {
        let shots = live.shots
        if !shots.all.isEmpty || live.isListening {
            HStack(spacing: NTheme.Space.s) {
                if shots.all.isEmpty {
                    Image(systemName: "photo.on.rectangle").font(NTheme.Fonts.symbol(13)).foregroundStyle(NTheme.textTertiary)
                        .accessibilityHidden(true)
                } else {
                    ShotStack(shots: shots, namespace: images).padding(.leading, -4)
                }
                VStack(alignment: .leading, spacing: 2) {
                    if !shots.all.isEmpty { count(shots.all.count) }
                    if live.isListening { state }
                }
                Spacer(minLength: 0)
                if live.isListening {
                    if let fix, shots.all.isEmpty { NButton(fix.short, kind: .ghost, size: .small, action: fix.action).transition(.opacity) }
                    // Without the permission there is nothing else to choose.
                    if live.snapshots != .notAllowed { NMenu(icon: "ellipsis", label: L("Opções das imagens", "Image options"), items: items) }
                }
            }
            .frame(minHeight: NTheme.Space.row)
            .nAnimation(.control, value: live.snapshots)
            .nAnimation(.route, value: shots.all.count)
        }
    }

    private func count(_ count: Int) -> some View {
        Text(count == 1 ? L("1 imagem", "1 image") : L("\(count) imagens", "\(count) images"))
            .nText(.label, NTheme.textPrimary).contentTransition(.numericText())
    }

    @ViewBuilder
    private var state: some View {
        // Beside the stack there is only room for the way out, which also says what is wrong.
        if let fix, !live.shots.all.isEmpty {
            QuietButton(action: fix.action) { isHovered in
                Text(fix.long).nText(.caption, isHovered ? NTheme.textPrimary : NTheme.accentText).lineLimit(1).frame(minHeight: 20)
            }
        } else {
            HStack(spacing: 6) {
                if live.snapshots == .taking { NStatusDot(NTheme.accent, isLive: true, label: "").accessibilityHidden(true) }
                Text(words).nText(.caption, NTheme.textSecondary).lineLimit(1).contentTransition(.opacity)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var words: String {
        let hasShots = !live.shots.all.isEmpty
        return switch live.snapshots {
        case .taking: hasShots ? L("Guardando novas", "Saving new ones") : L("Guardando imagens", "Saving images")
        case .waiting: hasShots ? L("Automáticas", "Automatic") : L("Imagens automáticas", "Automatic images")
        case .paused: hasShots ? L("Em pausa", "Paused") : L("Imagens em pausa", "Images paused")
        case .off: L("Imagens desligadas", "Images off")
        case .notAllowed: L("Imagens sem permissão", "Images not allowed")
        }
    }

    /// What brings the images back, when they are not coming.
    private var fix: (short: String, long: String, action: @MainActor () -> Void)? {
        switch live.snapshots {
        case .off: (L("Ligar", "Turn on"), L("Ligar imagens", "Turn images on"), { Task { await live.setSnapshots(true) } })
        case .notAllowed: (L("Permitir", "Allow"), L("Permitir imagens", "Allow images"), { Task { await live.allowSnapshots() } })
        case .waiting, .taking, .paused: nil
        }
    }

    private var items: [NMenuItem] {
        var items: [NMenuItem] = []
        if live.snapshots != .off {
            items.append(NMenuItem(L("Desligar nesta reunião", "Turn off for this meeting"), symbol: "pause") { Task { await live.setSnapshots(false) } })
        }
        items.append(NMenuItem(L("Guardar imagem agora", "Save an image now"), symbol: "camera", isEnabled: !live.isTakingShot) {
            Task { await live.takeShot() }
        })
        return items
    }
}
