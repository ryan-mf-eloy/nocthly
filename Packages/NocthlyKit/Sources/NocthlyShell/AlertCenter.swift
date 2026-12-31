import AssistantFeature
import CaptureFeature
import ConnectionsFeature
import Foundation
import MeetingsFeature
import NocthlyCore
import Observation

/// Turns what happens in the background into notices, and their buttons into actions.
final class AlertCenter {
    private let services: AppServices
    private let notch: NotchModel
    private let settings: SettingsStore
    private let assistant: AssistantSession
    private let captures: CaptureFlow
    private let certificates: CertificateDesk
    private var tasks: [Task<Void, Never>] = []
    private var call: DetectedMeeting?
    private var certificateNotice: UUID?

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
        notch.onPeekAction = { [weak self] peek, action in self?.perform(action, on: peek) }
        tasks = [
            Task { [weak self, stream = services.meetingControl.detected()] in
                for await call in stream { self?.callChanged(to: call) }
            },
            Task { [notch, stream = services.meetingControl.mentions()] in
                for await mention in stream { MeetingPeeks.announce(mention, in: notch) }
            },
            Task { [weak self, certificates] in
                for await question in Observations({ certificates.question }) { self?.certificateQuestionChanged(to: question) }
            },
        ]
    }

    func stop() {
        for task in tasks { task.cancel() }
        tasks = []
        notch.onPeekAction = nil
    }

    /// The question is drawn over the open panel, whatever the screen. With the panel closed, a notice leads there.
    private func certificateQuestionChanged(to question: CertificateQuestion?) {
        if let certificateNotice { notch.send(.dismissPeek(id: certificateNotice)) }
        certificateNotice = nil
        guard let question, !notch.state.isExpanded else { return }
        let name = question.connectionName
        let notice = Peek(
            symbol: "lock.shield", title: L("Confirme a conexão com \(name)", "Confirm the connection to \(name)"),
            message: L("O certificado precisa da sua confirmação.", "Its certificate needs your confirmation."),
            route: .connections, duration: nil
        )
        certificateNotice = notice.id
        notch.send(.show(notice))
    }

    private func callChanged(to call: DetectedMeeting?) {
        let isNew = call != nil && self.call == nil
        self.call = call
        // The screen may be shared in a moment. The first run stays: it is the person's only way in.
        if isNew, settings.settings.privacy.collapsesWhenCallStarts, notch.state.route != .onboarding { notch.send(.close) }
        MeetingPeeks.announce(call, in: notch)
    }

    private func perform(_ action: Peek.Action, on peek: Peek) {
        _ = assistant.perform(action, of: peek) || captures.perform(action, on: peek)
            || MeetingPeeks.perform(action, on: peek, call: call, services: services, notch: notch)
    }
}
