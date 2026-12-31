import Foundation
import NocthlyCore
import Observation

/// An answer about a meeting that is no longer being written.
public struct EndedAnswer {
    let meetingID: UUID
    let exchange: AskModel.Exchange
}

/// What has to outlive the panel, which forgets its screens when it closes: a request to assist made elsewhere or not
/// answered yet, the questions asked about each meeting, with the answers still being written, and the reminders already
/// created.
@Observable
public final class MeetingsDesk {
    /// Where to go inside a meeting that is about to open.
    struct Target: Hashable, Sendable {
        var meetingID: UUID
        var time: TimeInterval
        var query: String
    }

    public static let shared = MeetingsDesk()

    private(set) var request: MeetingStartRequest?
    private(set) var target: Target?
    private(set) var remindedInsights: Set<UUID> = []
    /// What was taken away. It is deleted, but a meeting going on takes a moment to notice.
    private(set) var dismissedInsights: Set<UUID> = []
    @ObservationIgnored private var asking: (request: MeetingStartRequest, choices: ConsentModel.Choices, since: Date)?
    /// The meetings with an answer being written, the latest last.
    private(set) var answering: [UUID] = []
    /// Called with each answer that ended without being stopped, also with the panel closed.
    @ObservationIgnored public var onAnswer: (EndedAnswer) -> Void = { _ in }
    @ObservationIgnored private var askModels: [UUID: AskModel] = [:]
    @ObservationIgnored private var askOrder: [UUID] = []
    /// Makes final what the notice on screen can still undo.
    @ObservationIgnored var settleNotice: (@MainActor () -> Void)?
    /// Deletions on their way.
    @ObservationIgnored private var work: [UUID: Task<Void, Never>] = [:]

    private static let rememberedMeetings = 8
    /// After this long the call is probably another one.
    private static let consentLasts: TimeInterval = 10 * 60

    init() {}

    /// What to show beside the closed notch. A meeting going on shows it by itself.
    public var activity: LiveActivity? { answering.last.map { .answering(meeting: $0) } }

    /// Before the app quits: what was deleted is gone, even if it could still be undone. The person saw it go. Answers end
    /// where they are.
    public func finishWork() async {
        askModels.values.forEach { $0.stop() }
        settleNotice?()
        settleNotice = nil
        for task in work.values { await task.value }
    }

    /// Does what a notice was holding, in a task that quitting waits for.
    func carryOut(_ body: @escaping @MainActor () async -> Void) {
        let id = UUID()
        work[id] = Task { [weak self] in
            await body()
            self?.work[id] = nil
        }
    }

    /// Opens the consent step for a call or an event. Nothing is heard until the person confirms there.
    public func assist(_ request: MeetingStartRequest, in notch: NotchModel) {
        self.request = request
        notch.send(.open(.meetings(meeting: nil)))
    }

    /// The screen takes the request once.
    func takeRequest() -> MeetingStartRequest? {
        guard let request else { return nil }
        self.request = nil
        return request
    }

    /// Pasting the notice in the call's chat is a click outside, which closes the panel. The question has to be there
    /// when the person comes back, with what they chose, because that is what the notice in the chat says. The
    /// confirmation is not kept.
    func keepAsking(_ request: MeetingStartRequest, choices: ConsentModel.Choices, at now: Date) { asking = (request, choices, now) }

    /// What was chosen for this same call, whichever button brought the person back to it.
    func choices(for request: MeetingStartRequest, at now: Date) -> ConsentModel.Choices {
        guard let known = isAsking(at: now), known.call?.bundleID == request.call?.bundleID else { return ConsentModel.Choices() }
        if let event = request.event, let other = known.event, event.id != other.id { return ConsentModel.Choices() }
        return asking?.choices ?? ConsentModel.Choices()
    }

    func stopAsking() { asking = nil }

    func isAsking(at now: Date) -> MeetingStartRequest? {
        guard let asking, now.timeIntervalSince(asking.since) < Self.consentLasts else { return nil }
        return asking.request
    }

    func open(_ target: Target, in notch: NotchModel) {
        self.target = target
        notch.send(.open(.meetings(meeting: target.meetingID)))
    }

    func takeTarget(for meetingID: UUID) -> Target? {
        guard let target, target.meetingID == meetingID else { return nil }
        self.target = nil
        return target
    }

    func didRemind(_ insightID: UUID) { remindedInsights.insert(insightID) }
    func dismiss(_ insightID: UUID) { dismissedInsights.insert(insightID) }
    func bringBack(_ insightID: UUID) { dismissedInsights.remove(insightID) }

    func ask(about meetingID: UUID, control: any MeetingControlling) -> AskModel {
        askOrder.removeAll { $0 == meetingID }
        askOrder.append(meetingID)
        while askOrder.count > Self.rememberedMeetings,
              // An answer on its way, or a question not sent yet, is not forgotten.
              let index = askOrder.firstIndex(where: { id in
                  id != meetingID && askModels[id].map { !$0.isWriting && $0.draft.isEmpty } ?? true
              }) {
            askModels[askOrder.remove(at: index)] = nil
        }
        if let known = askModels[meetingID] { return known }
        let model = AskModel(meetingID: meetingID, control: control)
        model.onStart = { [weak self] in self?.answering.append(meetingID) }
        model.onEnd = { [weak self] exchange in
            self?.answering.removeAll { $0 == meetingID }
            if exchange.state != .stopped { self?.onAnswer(EndedAnswer(meetingID: meetingID, exchange: exchange)) }
        }
        askModels[meetingID] = model
        return model
    }

    /// The person took the meeting away. What was written stays, for the undo.
    func stopAnswer(about meetingID: UUID) { askModels[meetingID]?.stop() }

    /// Puts an answer in front, before its meeting opens.
    func reveal(_ exchange: UUID, in meetingID: UUID) { askModels[meetingID]?.reveal(exchange) }

    /// The meeting is on screen: the notices about its answers have nothing left to tell.
    func saw(_ meetingID: UUID, in notch: NotchModel) {
        for exchange in askModels[meetingID]?.exchanges ?? [] where notch.state.peeks.contains(where: { $0.id == exchange.id }) {
            notch.send(.dismissPeek(id: exchange.id))
        }
    }

    func forget(_ meetingID: UUID) {
        stopAnswer(about: meetingID)
        askModels[meetingID] = nil
        askOrder.removeAll { $0 == meetingID }
    }
}
