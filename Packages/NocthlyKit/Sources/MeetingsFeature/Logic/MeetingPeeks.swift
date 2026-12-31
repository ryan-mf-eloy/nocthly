import Foundation
import NocthlyCore

/// The notices of the meetings area. The app shell shows them and sends the chosen action back to `perform`.
public nonisolated enum MeetingPeeks {
    public enum ActionID {
        /// Opens the consent step for the detected call. It never starts by itself.
        public static let assist = "meeting.assist"
        public static let ignore = "meeting.ignore"
        /// Copies the suggested answer, which is the message of the notice.
        public static let copyAnswer = "meeting.copyAnswer"
        /// Opens the meeting the notice is about.
        public static let open = "meeting.open"
    }

    /// The notice of a detected call. There is only one at a time.
    public static let detectedID = UUID(uuidString: "6E6F6374-686C-4D65-8574-696E67000001") ?? UUID()

    /// "Meeting on Zoom. Assist?"
    /// - Parameter project: where the meeting will go. The step after the notice can change it.
    public static func detected(_ call: DetectedMeeting, in project: Project? = nil) -> Peek {
        let title = call.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let question = project.map { L("Quer que o Nocthly acompanhe em \($0.name)?", "Should Nocthly assist in \($0.name)?") }
            ?? L("Quer que o Nocthly acompanhe?", "Should Nocthly assist?")
        return Peek(
            id: detectedID, symbol: "video.fill", service: CallService.id(of: call),
            title: call.appName.isEmpty ? L("Reunião detectada", "Meeting detected") : L("Reunião no \(call.appName)", "\(call.appName) meeting"),
            message: title.isEmpty ? question : [title, project?.name].compactMap(\.self).joined(separator: " · "),
            actions: [
                Peek.Action(id: ActionID.assist, title: L("Acompanhar", "Assist"), isPrimary: true),
                Peek.Action(id: ActionID.ignore, title: L("Agora não", "Not now")),
            ],
            route: .meetings(meeting: nil), duration: 20
        )
    }

    /// "You were called": the question, and the suggested answer once there is one, or that there will be none.
    ///
    /// The waiting notice and the answered one have different ids, because a notice leaves on the timer of its id.
    public static func called(_ mention: MeetingMention) -> Peek {
        // Read out loud, as in the meeting itself.
        let answer = SpokenAnswer(mention.insight.detail ?? "").text
        let question = mention.question.trimmingCharacters(in: .whitespacesAndNewlines)
        let open = Peek.Action(id: ActionID.open, title: L("Ver na reunião", "See in meeting"))
        let waiting = mention.isUnanswered ? MeetingText.noAnswer : L("Chamaram você. Buscando uma resposta…", "Your name came up. Looking for an answer…")
        return Peek(
            id: answer.isEmpty && !mention.isUnanswered ? waitingID(of: mention) : mention.insight.id, symbol: "person.wave.2.fill",
            title: question.isEmpty ? L("Chamaram você", "Your name came up") : question,
            message: answer.isEmpty ? waiting : answer, leadsWithMessage: !answer.isEmpty,
            actions: answer.isEmpty
                ? [open]
                : [Peek.Action(id: ActionID.copyAnswer, title: L("Copiar resposta", "Copy answer"), isPrimary: true), open],
            route: .meetings(meeting: mention.meetingID), duration: answer.isEmpty ? 15 : 25
        )
    }

    /// The insight's id with its last byte flipped.
    private static func waitingID(of mention: MeetingMention) -> UUID {
        var bytes = mention.insight.id.uuid
        bytes.15 = ~bytes.15
        return UUID(uuid: bytes)
    }

    /// Shows or withdraws the notice of a detected call. Feed it every value of `MeetingControlling.detected()`.
    @MainActor
    public static func announce(_ call: DetectedMeeting?, in notch: NotchModel) {
        if let call { notch.send(.show(detected(call))) } else { notch.send(.dismissPeek(id: detectedID)) }
    }

    /// The same, and the notice says where the meeting will go.
    @MainActor
    public static func announce(_ call: DetectedMeeting?, services: AppServices, in notch: NotchModel) async {
        guard let call else { return announce(nil, in: notch) }
        let project = await MeetingPlace.project(for: MeetingStartRequest(call: call), services: services)
        notch.send(.show(detected(call, in: project)))
    }

    /// Shows that the person was called, and later replaces it with the answer. Feed it every value of
    /// `MeetingControlling.mentions()`. Silent while the meeting itself is on screen.
    @MainActor
    public static func announce(_ mention: MeetingMention, in notch: NotchModel) {
        guard notch.state.phase != .expanded(.meetings(meeting: mention.meetingID)) else { return }
        let notice = called(mention)
        notch.send(.show(notice))
        // Only then the first one goes, so the notch changes its text without closing in between.
        let waiting = waitingID(of: mention)
        if notice.id != waiting { notch.send(.dismissPeek(id: waiting)) }
    }

    /// Does what a button of one of these notices says.
    /// - Parameter call: the call last seen on `MeetingControlling.detected()`, for `ActionID.assist`.
    /// - Returns: `false` when the action belongs to somebody else.
    @MainActor
    @discardableResult
    public static func perform(
        _ action: Peek.Action, on peek: Peek, call: DetectedMeeting?, services: AppServices, notch: NotchModel
    ) -> Bool {
        switch action.id {
        case ActionID.assist: MeetingsDesk.shared.assist(MeetingStartRequest(call: call), in: notch)
        case ActionID.ignore: break
        case ActionID.copyAnswer: services.system.copyToClipboard(peek.message)
        case ActionID.open: notch.send(.open(peek.route ?? .meetings(meeting: nil)))
        default: return false
        }
        return true
    }
}
