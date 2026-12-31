import Foundation
import NocthlyCore

/// The notices of the meetings area. The app shell shows them and sends the chosen action back to `perform`.
public nonisolated enum MeetingPeeks {
    public enum ActionID {
        /// Opens the consent step for the detected call. It never starts by itself.
        public static let assist = "meeting.assist"
        public static let ignore = "meeting.ignore"
        /// No more notices about the calls of this app, and the way back.
        public static let mute = "meeting.mute", unmute = "meeting.unmute"
        /// Copies the suggested answer, which is the message of the notice.
        public static let copyAnswer = "meeting.copyAnswer"
        /// Opens the meeting the notice is about.
        public static let open = "meeting.open"
    }

    /// The notice of a detected call. There is only one at a time.
    public static let detectedID = UUID(uuidString: "6E6F6374-686C-4D65-8574-696E67000001") ?? UUID()

    /// "Meeting on Zoom. Assist?"
    /// - Parameter project: where the meeting will go. The step after the notice can change it.
    public static func detected(_ details: CallDetails, in project: Project? = nil) -> Peek {
        let call = details.call
        let question = project.map { L("Quer que o Nocthly acompanhe em \($0.name)?", "Should Nocthly assist in \($0.name)?") }
            ?? L("Quer que o Nocthly acompanhe?", "Should Nocthly assist?")
        return Peek(
            id: detectedID, symbol: "video.fill", service: CallService.id(of: call), app: call.bundleID,
            title: call.appName.isEmpty ? L("Reunião detectada", "Meeting detected") : L("Reunião no \(call.appName)", "\(call.appName) meeting"),
            message: MeetingStartRequest(details).name.map { [$0, project?.name].compactMap(\.self).joined(separator: " · ") } ?? question,
            actions: [
                Peek.Action(id: ActionID.assist, title: L("Acompanhar", "Assist"), isPrimary: true),
                Peek.Action(id: ActionID.ignore, title: L("Agora não", "Not now")),
                Peek.Action(
                    id: ActionID.mute,
                    title: call.isInBrowser
                        ? L("Não avisar mais deste navegador", "Stop telling me about this browser")
                        : L("Não avisar mais deste app", "Stop telling me about this app"),
                    symbol: "bell.slash"
                ),
            ],
            route: .meetings(meeting: nil), duration: 20
        )
    }

    /// Says what a small button without words did, and undoes it.
    public static func muted(_ peek: Peek) -> Peek {
        // In a browser, what went quiet is the browser and not the service.
        let isBrowser = DetectedMeeting(bundleID: peek.app ?? "", appName: "").isInBrowser
        return Peek(
            symbol: "bell.slash", service: isBrowser ? nil : peek.service, app: peek.app,
            title: isBrowser ? L("Sem mais avisos deste navegador", "No more notices from this browser") : L("Sem mais avisos deste app", "No more notices from this app"),
            message: L("Você muda isso em Ajustes, Reuniões.", "You can change it in Settings, Meetings."),
            actions: [Peek.Action(id: ActionID.unmute, title: L("Desfazer", "Undo"))], route: .settings(.meetings), duration: 8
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

    /// The answer to a question about a meeting, or why there is none.
    static func answered(_ answer: EndedAnswer) -> Peek {
        let open = Peek.Action(id: ActionID.open, title: L("Ver na reunião", "See in meeting"), isPrimary: true)
        let route = NotchRoute.meetings(meeting: answer.meetingID)
        if case .failed(let message) = answer.exchange.state {
            return Peek(
                id: answer.exchange.id, symbol: "exclamationmark.triangle", title: L("A resposta parou", "The answer stopped"),
                message: message, actions: [open], route: route, duration: 8
            )
        }
        return Peek(
            id: answer.exchange.id, symbol: "text.bubble", title: answer.exchange.question,
            message: opening(of: answer.exchange.answer), leadsWithMessage: true, actions: [open], route: route, duration: 25
        )
    }

    /// How an answer begins, in one paragraph: a notice has no room for headings and lists.
    static func opening(of answer: String, limit: Int = 320) -> String {
        let lines = SpokenAnswer(answer).text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let body = lines.filter { !$0.hasPrefix("#") }
        let text = (body.isEmpty ? lines : body)
            .map { String($0.trimmingPrefix(/(#{1,6}|>|[-*+•]|\d{1,2}[.)])\s+/)) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        guard text.count > limit else { return text }
        let start = text.prefix(limit), end = start.lastIndex(of: " ") ?? start.endIndex
        return text[..<end].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) + "…"
    }

    /// The insight's id with its last byte flipped.
    private static func waitingID(of mention: MeetingMention) -> UUID {
        var bytes = mention.insight.id.uuid
        bytes.15 = ~bytes.15
        return UUID(uuid: bytes)
    }

    /// Shows or withdraws the notice of a detected call, as often as the settings say. It tells where the meeting will go.
    /// Feed it every value of `MeetingControlling.detected()`.
    /// - Returns: what there is to assist, for `ActionID.assist`. `nil` when nothing was shown.
    @MainActor
    @discardableResult
    public static func announce(
        _ call: DetectedMeeting?, settings: AppSettings.Meetings, services: AppServices, in notch: NotchModel
    ) async -> MeetingStartRequest? {
        guard let call, settings.detectsMeetings, !settings.mutedApps.contains(call.bundleID) else {
            notch.send(.dismissPeek(id: detectedID))
            return nil
        }
        let details = await services.meetingControl.details(of: call), request = MeetingStartRequest(details)
        // Seen, closed, ignored or answered, it was told once. The meetings screen still offers it.
        guard settings.repeatsNotices || !details.isReturning else {
            // What is still on the screen is about the call before this one.
            notch.send(.dismissPeek(id: detectedID))
            return nil
        }
        let project = await MeetingPlace.project(for: request, services: services)
        notch.send(.show(detected(details, in: project)))
        return request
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

    /// Tells of an answer that ended while the person was looking at something else. Feed it every `MeetingsDesk.onAnswer`.
    @MainActor
    public static func announce(_ answer: EndedAnswer, services: AppServices, in notch: NotchModel) async {
        // The meetings can be erased in the settings while an answer is on its way.
        guard let record = try? await services.meetings.record(id: answer.meetingID), record.meeting.id == answer.meetingID,
              notch.state.phase != .expanded(.meetings(meeting: answer.meetingID))
        else { return }
        notch.send(.show(answered(answer)))
    }

    /// Call it before a notice opens its screen: a meeting shows the answer the notice was about.
    @MainActor
    public static func willOpen(_ peek: Peek) {
        if case .meetings(let meeting?) = peek.route { MeetingsDesk.shared.reveal(peek.id, in: meeting) }
    }

    /// Does what a button of one of these notices says.
    /// - Parameter request: what `announce` told there is to assist.
    /// - Returns: `false` when the action belongs to somebody else.
    @MainActor
    @discardableResult
    public static func perform(
        _ action: Peek.Action, on peek: Peek, request: MeetingStartRequest?, settings: SettingsStore, services: AppServices, notch: NotchModel
    ) -> Bool {
        switch action.id {
        case ActionID.assist: MeetingsDesk.shared.assist(request ?? MeetingStartRequest(), in: notch)
        case ActionID.ignore: break
        case ActionID.mute:
            guard let app = peek.app, !settings.settings.meetings.mutedApps.contains(app) else { break }
            settings.settings.meetings.mutedApps.append(app)
            notch.send(.show(muted(peek)))
        case ActionID.unmute: settings.settings.meetings.mutedApps.removeAll { $0 == peek.app }
        case ActionID.copyAnswer: services.system.copyToClipboard(peek.message)
        case ActionID.open:
            willOpen(peek)
            notch.send(.open(peek.route ?? .meetings(meeting: nil)))
        default: return false
        }
        return true
    }
}
