import CaptureFeature
import MeetingsFeature
import NocthlyCore
import NocthlyDesign
import NocthlyNotch
import SwiftUI

extension ShellContext {
    /// What goes where in the notch.
    var slots: NotchSlots {
        NotchSlots(
            background: { PanelBackground(settings: settings, backdrop: $0) },
            expanded: { PanelView(context: self, route: $0) },
            navigation: { NavigationBar(notch: notch, assistant: assistant, route: $0).nocthlyEnvironment(reducesMotion: reducesMotion) },
            compactLeading: { CompactLeading(context: self, activity: $0) },
            compactTrailing: { CompactTrailing(context: self, activity: $0) },
            peek: { peek in
                PeekView(
                    peek: peek,
                    onOpen: { open(peek) },
                    onAction: { notch.choose($0, on: peek) },
                    onDismiss: { notch.send(.dismissPeek(id: peek.id)) }
                )
                .nocthlyEnvironment(reducesMotion: reducesMotion)
            }
        )
    }

    private var reducesMotion: Bool { settings.settings.appearance.reducesMotion }

    private func open(_ peek: Peek) {
        notch.send(.dismissPeek(id: peek.id))
        if let route = peek.route { notch.send(.open(route)) }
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
        case .agentWorking: NocthlyFace(mood: .thinking).frame(width: 20, height: 20).accessibilityHidden(true)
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
        }
    }
}
