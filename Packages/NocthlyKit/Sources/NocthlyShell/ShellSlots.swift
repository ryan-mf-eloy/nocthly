import CaptureFeature
import MeetingsFeature
import NocthlyCore
import NocthlyDesign
import NocthlyNotch
import NocthlyShortcuts
import PlayerFeature
import SwiftUI

extension ShellContext {
    /// What goes where in the notch.
    var slots: NotchSlots {
        NotchSlots(
            background: { PanelBackground(settings: settings, backdrop: $0) },
            expanded: { PanelView(context: self, route: $0).equatable() },
            navigation: {
                NavigationBar(notch: notch, assistant: assistant, route: $0, onQuit: askToQuit)
                    // The names of the icons show below them, and what floats never leaves the space it is given.
                    .padding(.bottom, NavigationBar.roomForNames)
                    .modifier(ShellStyle(settings: settings))
                    .padding(.bottom, -NavigationBar.roomForNames)
            },
            compactMiddle: { activity in
                // The ears say what it is. This only makes the click work all along the notch.
                if case .playing = activity { Color.clear.contentShape(Rectangle()).onTapGesture { notch.send(.open(.player)) } }
            },
            compactLeading: { CompactLeading(context: self, activity: $0).modifier(ShellStyle(settings: settings)) },
            compactTrailing: { CompactTrailing(context: self, activity: $0).modifier(ShellStyle(settings: settings)) },
            peek: { notice($0).modifier(ShellStyle(settings: settings)) }
        )
    }

    @ViewBuilder func notice(_ peek: Peek) -> some View {
        if peek.isTrack {
            TrackNotice(services: services, peek: peek) { open(peek) }
        } else if peek.event != nil {
            EventNotice(peek: peek, isPointedAt: notch.state.heldNotice == peek.id, onOpen: { open(peek) }) { url in
                services.system.open(url)
                notch.send(.dismissPeek(id: peek.id))
            }
        } else if peek.picture == nil {
            PeekView(
                peek: peek,
                onOpen: { open(peek) },
                onAction: { notch.choose($0, on: peek) },
                onDismiss: { notch.send(.dismissPeek(id: peek.id)) }
            )
        } else {
            CaptureNotice(
                peek: peek,
                onOpen: { open(peek) },
                onAction: { notch.choose($0, on: peek) },
                onDismiss: { notch.send(.dismissPeek(id: peek.id)) }
            )
        }
    }

    private func open(_ peek: Peek) {
        MeetingPeeks.willOpen(peek)
        notch.send(.dismissPeek(id: peek.id))
        if let route = peek.route { notch.send(.open(route)) }
    }
}

/// The look and the language of everything in the notch.
struct ShellStyle: ViewModifier {
    let settings: SettingsStore

    func body(content: Content) -> some View {
        content
            .nocthlyEnvironment(reducesMotion: settings.settings.appearance.reducesMotion)
            // Strings are chosen when a view is drawn, so another language means drawing everything again.
            .id(settings.settings.general.language)
    }
}

/// At the left of the closed notch: what is running.
private struct CompactLeading: View {
    let context: ShellContext
    let activity: LiveActivity

    var body: some View {
        switch activity {
        case .meeting: MeetingCompactLeading(services: context.services)
        case .recording(let startedAt): RecordingCompactLeading(startedAt: startedAt)
        case .agentWorking, .answering: NocthlyFace(mood: .thinking).frame(width: 20, height: 20).accessibilityHidden(true)
        case .permission(let kind):
            Image(systemName: kind.symbol).font(NTheme.Fonts.symbol(13, weight: .medium)).foregroundStyle(NTheme.textPrimary)
                .accessibilityLabel(kind.name)
        case .playing: PlayerCompactLeading(services: context.services) { context.notch.send(.open(.player)) }
        case .greeting: WakingFace()
        }
    }
}

/// At the right of the closed notch: for how long, or how to stop it.
private struct CompactTrailing: View {
    let context: ShellContext
    let activity: LiveActivity

    var body: some View {
        switch activity {
        case .meeting: MeetingCompactTrailing(services: context.services)
        case .recording:
            RecordingCompactTrailing(isFinishing: context.captures.isFinishingRecording) { context.captures.stopRecording() }
        case .agentWorking: NSpinner().accessibilityLabel(L("O assistente está trabalhando", "The assistant is working"))
        case .answering: NSpinner().accessibilityLabel(L("Respondendo sobre a reunião", "Answering about the meeting"))
        case .permission: NSpinner().accessibilityLabel(L("Esperando a sua resposta", "Waiting for your answer"))
        case .playing: PlayerCompactTrailing(services: context.services) { context.notch.send(.open(.player)) }
        case .greeting:
            Text(HotkeyStore.shared.keys(for: .toggle).joined(separator: " "))
                .nText(.captionStrong, NTheme.textSecondary)
                .fixedSize()
                .accessibilityLabel(L("Atalho para abrir o Nocthly", "Shortcut that opens Nocthly"))
        }
    }
}

/// Opens its eyes a moment after it shows up.
private struct WakingFace: View {
    @State private var isAwake = false

    var body: some View {
        NocthlyFace(mood: isAwake ? .neutral : .sleeping)
            .frame(width: 20, height: 20)
            .foregroundStyle(NTheme.textPrimary)
            .task {
                try? await Task.sleep(for: .milliseconds(450))
                isAwake = true
            }
    }
}
