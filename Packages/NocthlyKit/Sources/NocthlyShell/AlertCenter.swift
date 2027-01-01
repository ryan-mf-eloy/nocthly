import AssistantFeature
import CaptureFeature
import ConnectionsFeature
import Foundation
import MeetingsFeature
import NocthlyCore
import NocthlyDesign

/// Turns what happens in the background into notices, and their buttons into actions.
final class AlertCenter {
    private let services: AppServices
    private let notch: NotchModel
    private let settings: SettingsStore
    private let assistant: AssistantSession
    private let captures: CaptureFlow
    private let certificates: CertificateDesk
    /// Another one in tests, where many run at once.
    var desk = MeetingsDesk.shared
    private var tasks: [Task<Void, Never>] = []
    private var events: EventWatch?
    private var call: DetectedMeeting?
    /// What the notice of the call offers to assist.
    private var request: MeetingStartRequest?
    private var certificateNotice: UUID?
    private let quitNotice = UUID(), secretsNotice = UUID()
    /// The person's answers to `askToQuit`.
    var onQuitAnyway: () -> Void = {}
    var onReviewEditors: () -> Void = {}

    private enum ActionID {
        static let secrets = "shell.secrets"
        static let quit = "shell.quit", review = "shell.review", stay = "shell.stay"
    }

    init(
        services: AppServices, notch: NotchModel, settings: SettingsStore, assistant: AssistantSession,
        captures: CaptureFlow, certificates: CertificateDesk
    ) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.assistant = assistant
        self.captures = captures
        self.certificates = certificates
    }

    func start() {
        guard tasks.isEmpty else { return }
        services.calendarDesk?.onArrival = { [weak self] in self?.arrived($0) }
        notch.onPeekAction = { [weak self] peek, action in self?.perform(action, on: peek) }
        let events = EventWatch(services: services, notch: notch, settings: settings)
        self.events = events
        desk.onAnswer = { [notch, services] answer in Task { await MeetingPeeks.announce(answer, services: services, in: notch) } }
        tasks = [
            Task { [weak self, stream = services.meetingControl.detected()] in
                for await call in stream { await self?.callChanged(to: call) }
            },
            Task { [notch, stream = services.meetingControl.mentions()] in
                for await mention in stream { MeetingPeeks.announce(mention, in: notch) }
            },
            // The question is drawn over the open panel, whatever the screen. With the panel closed, a notice leads there.
            follow({ [notch, certificates] in notch.state.isExpanded ? nil : certificates.question }) { [weak self] in
                self?.announce($0)
            },
            // Said before the Mac asks, or its window would come from nowhere. Once: after that, the screens that need it say so.
            follow({ [desk = services.secretsDesk] in desk?.isClosed == true }) { [notch, secretsNotice] isClosed in
                notch.send(isClosed ? .show(Self.secretsPeek(id: secretsNotice)) : .dismissPeek(id: secretsNotice))
            },
        ] + events.start()
    }

    func stop() {
        for task in tasks { task.cancel() }
        tasks = []
        events?.stop()
        events = nil
        notch.onPeekAction = nil
        desk.onAnswer = { _ in }
        services.calendarDesk?.onArrival = { _ in }
    }

    static func secretsPeek(id: UUID = UUID()) -> Peek {
        Peek(
            id: id, symbol: "key", title: SecretsWords.title, message: SecretsWords.reason,
            actions: [Peek.Action(id: ActionID.secrets, title: SecretsWords.button, isPrimary: true)], duration: nil
        )
    }

    /// Asks before quitting. Annotations that were not saved would be lost; everything else is saved on the way out.
    func askToQuit() {
        let losesAnnotations = captures.unsavedEditors > 0
        notch.send(.show(Peek(
            id: quitNotice, symbol: losesAnnotations ? "pencil.and.outline" : "power",
            title: losesAnnotations
                ? L("Há anotações não salvas", "Some annotations are not saved") : L("Encerrar o Nocthly?", "Quit Nocthly?"),
            message: losesAnnotations
                ? L("Se você encerrar agora, elas se perdem.", "If you quit now, they are lost.")
                : notch.state.activities.allSatisfy({ if case .playing = $0 { true } else { false } })
                ? L("Os atalhos param até você abrir o app de novo.", "The shortcuts stop until you open the app again.")
                : L("O que está em curso é salvo e termina aqui.", "What is in progress is saved and ends here."),
            actions: losesAnnotations
                ? [
                    Peek.Action(id: ActionID.review, title: L("Ver anotações", "See them"), isPrimary: true),
                    Peek.Action(id: ActionID.quit, title: L("Encerrar assim mesmo", "Quit anyway")),
                ]
                : [
                    Peek.Action(id: ActionID.quit, title: L("Encerrar", "Quit"), isPrimary: true),
                    Peek.Action(id: ActionID.stay, title: L("Cancelar", "Cancel")),
                ],
            duration: nil
        )))
    }

    /// The page of the calendars celebrates by itself. Anywhere else, whoever added the account hears it here.
    private func arrived(_ account: CalendarAccount) {
        guard notch.state.phase != .expanded(.connections) else { return }
        notch.send(.show(Peek(
            symbol: "calendar", service: account.serviceID, title: L("Agenda conectada", "Calendar connected"), message: account.name, route: .connections
        )))
    }

    private func announce(_ question: CertificateQuestion?) {
        if let certificateNotice { notch.send(.dismissPeek(id: certificateNotice)) }
        certificateNotice = nil
        guard let question else { return }
        let name = question.connectionName
        let notice = Peek(
            symbol: "lock.shield", title: L("Confirme a conexão com \(name)", "Confirm the connection to \(name)"),
            message: L("O certificado precisa da sua confirmação.", "Its certificate needs your confirmation."),
            route: .connections, duration: nil
        )
        certificateNotice = notice.id
        notch.send(.show(notice))
    }

    private func callChanged(to call: DetectedMeeting?) async {
        let isNew = call != nil && self.call == nil
        self.call = call
        // The screen may be shared in a moment. The first run stays: it is the person's only way in.
        if isNew, settings.settings.privacy.collapsesWhenCallStarts, notch.state.route != .onboarding { notch.send(.close) }
        request = await MeetingPeeks.announce(call, settings: settings.settings.meetings, services: services, in: notch)
    }

    private func perform(_ action: Peek.Action, on peek: Peek) {
        switch action.id {
        case ActionID.secrets: return _ = Task { [desk = services.secretsDesk] in await desk?.open() }
        case ActionID.quit: return onQuitAnyway()
        case ActionID.review: return onReviewEditors()
        case ActionID.stay: return
        default: break
        }
        _ = assistant.perform(action, of: peek) || captures.perform(action, on: peek)
            || MeetingPeeks.perform(action, on: peek, request: request, settings: settings, services: services, notch: notch)
    }
}
