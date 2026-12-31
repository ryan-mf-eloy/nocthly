import Foundation
import NocthlyCore
import NocthlyDesign
import Observation

/// Chooses what the meetings area shows: the list, the consent step, the meeting going on or a past one.
@Observable
final class MeetingsModel {
    enum Screen {
        /// Until the service says whether a meeting is running, which takes an instant.
        case waiting
        case list
        case consent(ConsentModel)
        case live(LiveMeetingModel)
        case past(PastMeetingModel)

        var id: String {
            switch self {
            case .waiting: "waiting"
            case .list: "list"
            case .consent: "consent"
            case .live(let model): "live-\(model.meetingID)"
            case .past(let model): "past-\(model.meetingID)"
            }
        }
    }

    private(set) var screen = Screen.waiting
    private(set) var live: LiveMeetingModel?
    let list: MeetingListModel

    /// Deleting waits for this to leave, so that its button can still undo.
    var toast: NToastItem? {
        didSet { if doomed != nil, toast?.id != doomed?.toastID { commitDeletion() } }
    }

    @ObservationIgnored let services: AppServices
    @ObservationIgnored let notch: NotchModel
    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored let clock: MeetingsClock
    @ObservationIgnored let desk: MeetingsDesk
    @ObservationIgnored private var consent: ConsentModel?
    @ObservationIgnored private var past: PastMeetingModel?
    @ObservationIgnored private var isReady = false
    /// Opening the area goes straight to the meeting going on; coming back from it shows the list.
    @ObservationIgnored private var opensRunningMeeting: Bool
    @ObservationIgnored private var doomed: (meetingID: UUID, toastID: UUID)?
    @ObservationIgnored private var hidden: Set<UUID> = [] { didSet { list.leaveOut(hidden: hidden, live: live?.meetingID) } }

    init(
        services: AppServices, notch: NotchModel, settings: SettingsStore, clock: MeetingsClock = MeetingsClock(),
        desk: MeetingsDesk? = nil, opensRunningMeeting: Bool = true
    ) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.clock = clock
        self.desk = desk ?? .shared
        self.opensRunningMeeting = opensRunningMeeting
        list = MeetingListModel(services: services, clock: clock)
    }

    // MARK: Following

    func followLive() async {
        for await value in services.meetingControl.live() { receive(value) }
    }

    func receive(_ value: LiveMeeting?) {
        if let value {
            if let live, live.meetingID == value.record.meeting.id {
                live.receive(value)
                guard !isReady else { return }
            } else {
                live = LiveMeetingModel(value, services: services, desk: desk) { [weak self] in self?.toast = $0 }
            }
        } else if live != nil {
            live = nil
        } else if isReady {
            return
        }
        list.leaveOut(hidden: hidden, live: live?.meetingID)
        isReady = true
        settle()
    }

    /// Call it when the route changes and when a request to assist arrives.
    func settle() {
        guard isReady, case .meetings = notch.state.route else { return }
        // It may change the route.
        if let request = desk.takeRequest() { ask(request) }
        guard case .meetings(let meetingID) = notch.state.route else { return }
        guard let meetingID else {
            past = nil
            if consent == nil, live?.isRunning != true, let request = desk.isAsking(at: clock.now()) { ask(request) }
            if let consent {
                screen = .consent(consent)
            } else if opensRunningMeeting, let live, live.isRunning {
                opensRunningMeeting = false
                notch.send(.open(.meetings(meeting: live.meetingID)))
                screen = .live(live)
            } else {
                opensRunningMeeting = false
                screen = .list
            }
            return
        }
        opensRunningMeeting = false
        forgetConsent()
        if let live, live.meetingID == meetingID {
            past = nil
            screen = .live(live)
            return
        }
        if past?.meetingID != meetingID {
            past = PastMeetingModel(meetingID: meetingID, services: services, desk: desk) { [weak self] in self?.toast = $0 }
        }
        if let past { screen = .past(past) }
    }

    /// The panel closed: nobody can undo or read any more.
    func leave() {
        commitDeletion()
        desk.stopAnswers()
    }

    // MARK: Going around

    func open(_ meetingID: UUID) { notch.send(.open(.meetings(meeting: meetingID))) }

    func open(_ meetingID: UUID, at time: TimeInterval, query: String) {
        desk.open(MeetingsDesk.Target(meetingID: meetingID, time: time, query: query), in: notch)
    }

    func openSelection() {
        guard let id = list.selection else { return }
        if let first = list.results?.first(where: { $0.id == id })?.moments.first {
            open(id, at: first.start, query: list.query)
        } else {
            open(id)
        }
    }

    func back() { notch.send(.open(.meetings(meeting: nil))) }

    /// Leaves the question in the assistant's field, together with what was already answered here.
    func continueInAssistant(_ exchange: AskModel.Exchange, about meeting: Meeting) {
        let subject = "Meeting \"\(MeetingText.title(of: meeting))\", id \(meeting.id.uuidString), started at \(meeting.startedAt.ISO8601Format())."
        let answered = "Answer already given to \"\(exchange.question)\": \(exchange.answer)"
        services.handoff.ask(AssistantDraft(text: exchange.question, context: AssistantContext(notes: [subject, answered])), in: notch)
    }

    // MARK: Starting

    /// Shows the consent step. It asks again every time.
    func ask(_ request: MeetingStartRequest) {
        // One meeting at a time: the running one is what the person wants to see.
        if let live, live.isRunning {
            open(live.meetingID)
            return
        }
        consent = ConsentModel(request: request, services: services, settings: settings.settings)
        desk.keepAsking(request, at: clock.now())
        if isReady, case .meetings(nil) = notch.state.route, let consent { screen = .consent(consent) }
    }

    func cancelConsent() {
        forgetConsent()
        settle()
    }

    private func forgetConsent() {
        consent = nil
        desk.stopAsking()
    }

    func confirmConsent() async {
        guard let consent, let id = await consent.start() else { return }
        forgetConsent()
        open(id)
        settle()
    }

    func resume(_ live: LiveMeetingModel) async {
        guard await !live.resume() else { return }
        back()
        ask(MeetingStartRequest())
        settle()
    }

    // MARK: Deleting

    /// Hides the meeting at once and deletes it when the chance to undo is gone.
    func delete(_ meeting: Meeting) {
        commitDeletion()
        let item = NToastItem(L("“\(MeetingText.title(of: meeting))” foi apagada", "“\(MeetingText.title(of: meeting))” was deleted"), symbol: "trash", duration: 6) {
            [weak self] in self?.undoDeletion()
        }
        doomed = (meeting.id, item.id)
        hidden.insert(meeting.id)
        toast = item
        if case .meetings(meeting.id) = notch.state.route { back() }
    }

    func undoDeletion() {
        guard let doomed else { return }
        self.doomed = nil
        hidden.remove(doomed.meetingID)
    }

    func commitDeletion() {
        guard let id = doomed?.meetingID else { return }
        doomed = nil
        Task {
            do {
                try await services.meetings.delete(id: id)
                desk.forget(id)
            } catch {
                hidden.remove(id)
                toast = .failure(error.localizedDescription)
            }
        }
    }
}
