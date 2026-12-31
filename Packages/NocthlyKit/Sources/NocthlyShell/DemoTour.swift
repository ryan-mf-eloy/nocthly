import Foundation
import NocthlyCore
import NocthlyDemo

/// Walks through the screens with sample data, one step per `SIGUSR1`. CI and the README images use it.
public final class DemoTour {
    private let shell: Shell
    private var source: (any DispatchSourceSignal)?
    private var steps: [(name: String, show: (Shell) -> Void)]

    public init(_ shell: Shell) {
        self.shell = shell
        func open(_ route: NotchRoute) -> (Shell) -> Void { { $0.notch.send(.open(route)) } }
        func close(_ shell: Shell) {
            shell.notch.send(.close)
            for peek in shell.notch.state.peeks { shell.notch.send(.dismissPeek(id: peek.id)) }
        }
        steps = [
            ("home", open(.home)),
            ("assistant", open(.assistant(conversation: DemoData.conversationID))),
            ("meetings", open(.meetings(meeting: nil))),
            ("meeting-live", open(.meetings(meeting: DemoData.meetingID))),
            ("notes", open(.notes(note: nil))),
            ("note", open(.notes(note: DemoData.noteID))),
            ("captures", open(.captures(capture: nil))),
            ("connections", open(.connections)),
            ("settings", open(.settings(.general))),
            ("settings-appearance", open(.settings(.appearance))),
            ("settings-ai", open(.settings(.ai))),
            ("gradient", { shell in
                shell.settings.settings.appearance.background = .gradient
                shell.settings.settings.appearance.translucency = 0.8
                shell.notch.send(.open(.assistant(conversation: DemoData.conversationID)))
            }),
            ("gradient-home", open(.home)),
            ("onboarding", { shell in
                shell.settings.settings.appearance.background = .solid
                shell.notch.send(.open(.onboarding))
            }),
            ("closed", close),
            ("peek", { $0.notch.send(.show(Peek(
                symbol: "video", service: "zoom", title: L("Chamada no Zoom", "Zoom call"),
                message: L("Quer que eu acompanhe e anote?", "Should I follow along and take notes?"),
                actions: [
                    .init(id: "assist", title: L("Acompanhar", "Follow along"), isPrimary: true),
                    .init(id: "dismiss", title: L("Agora não", "Not now")),
                ],
                duration: nil
            ))) }),
            ("end", close),
        ]
    }

    /// Writes the name of each step to standard error once it is on its way.
    public func start() {
        signal(SIGUSR1, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.next() }
        }
        source.resume()
        self.source = source
    }

    private func next() {
        guard !steps.isEmpty else { return }
        let step = steps.removeFirst()
        step.show(shell)
        FileHandle.standardError.write(Data("tour \(step.name)\n".utf8))
    }
}
