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
    /// How far in the screen is, so that going back moves back.
    var depth: Int {
        switch screen {
        case .list: 0
        case .consent, .live, .past: 1
        // Whatever comes next takes its place without moving.
        case .waiting: notch.state.route == .meetings(meeting: nil) ? 0 : 1
        }
    }
    private(set) var live: LiveMeetingModel?
    let list: MeetingListModel
    let agenda: AgendaModel

    /// What was deleted waits for this to leave, so that its button can still undo.
    var toast: NToastItem? {
        didSet { if let notice, toast?.id != notice.item.id { settleToast() } }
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
    @ObservationIgnored private(set) var notice: Notice?
    @ObservationIgnored private let accountName: @MainActor () -> String
    @ObservationIgnored private var hidden: Set<UUID> = [] { didSet { list.leaveOut(hidden: hidden, live: live?.meetingID) } }

    init(
        services: AppServices, notch: NotchModel, settings: SettingsStore, clock: MeetingsClock = MeetingsClock(),
        desk: MeetingsDesk? = nil, opensRunningMeeting: Bool = true, accountName: @escaping @MainActor () -> String = { NSFullUserName() }
    ) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.clock = clock
        self.desk = desk ?? .shared
        self.opensRunningMeeting = opensRunningMeeting
        self.accountName = accountName
        list = MeetingListModel(services: services, clock: clock)
        agenda = AgendaModel(services: services, settings: settings, clock: clock)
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
                live = LiveMeetingModel(value, services: services, desk: desk) { [weak self] in self?.show($0) }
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

    /// Whether the person is looking at this area. What ends after a wait must not bring back a panel they closed.
    private var isOnScreen: Bool { if case .expanded(.meetings) = notch.state.phase { true } else { false } }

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
            } else if opensRunningMeeting, isOnScreen, let live, live.isRunning {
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
        if isOnScreen { desk.saw(meetingID, in: notch) }
        if let live, live.meetingID == meetingID {
            past = nil
            screen = .live(live)
            return
        }
        if past?.meetingID != meetingID {
            past = PastMeetingModel(meetingID: meetingID, services: services, desk: desk) { [weak self] in self?.show($0) }
        }
        if let past { screen = .past(past) }
    }

    func show(_ notice: Notice) {
        // This one first makes final what the previous one was holding.
        toast = notice.item
        self.notice = notice
        desk.settleNotice = nil
        if notice.onLeave != nil { desk.settleNotice = { [weak self] in self?.settleToast() } }
    }

    private func settleToast() {
        let onLeave = notice?.onLeave
        notice = nil
        desk.settleNotice = nil
        onLeave?()
    }

    /// The panel closed: nobody can undo any more. Answers go on, and a notice tells when they are ready.
    func leave() { settleToast() }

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

    // MARK: Projects

    var projects: ProjectDesk { services.projectDesk }

    /// Only told where the meetings of every project are together.
    func project(of meeting: Meeting) -> Project? { projects.current == nil ? projects.project(meeting.projectID) : nil }

    /// Moves a finished meeting, and offers the way back for a few seconds.
    func move(_ meeting: Meeting, to project: UUID?) {
        guard meeting.projectID != project else { return }
        let before = meeting.projectID, name = projects.project(project)?.name
        Task {
            do {
                let gone = try await services.projects.move(.meeting(meeting.id), to: project)
                show(.undoable(name.map { L("Agora em \($0)", "Now in \($0)") } ?? L("Fora do projeto", "Out of the project"), symbol: "checkmark") { [weak self] in
                    self?.putBack(gone, in: before, from: project)
                })
            } catch { show(.failure(error.localizedDescription)) }
        }
    }

    private func putBack(_ items: [ProjectItemID], in project: UUID?, from current: UUID?) {
        Task {
            do { try await services.projects.putBack(items, in: project, from: current) } catch { show(.failure(error.localizedDescription)) }
        }
    }

    /// Leaves the question in the assistant's field, together with what was already answered here.
    func continueInAssistant(_ exchange: AskModel.Exchange, about meeting: Meeting) {
        let subject = "Meeting \"\(MeetingText.title(of: meeting))\", id \(meeting.id.uuidString), started at \(meeting.startedAt.ISO8601Format())."
        let answered = "Answer already given to \"\(exchange.question)\": \(exchange.answer)"
        let context = AssistantContext(notes: [subject, answered], projectID: meeting.projectID)
        services.handoff.ask(AssistantDraft(text: exchange.question, context: context), in: notch)
    }

    // MARK: Language

    /// The meeting going on changes to it, and the next one begins with it.
    func speak(_ locale: String) {
        guard let live, live.isRunning else { return settings.settings.meetings.lastLocale = locale }
        // One that cannot be used would keep the next meeting from beginning.
        Task { if await services.meetingControl.setLanguage(locale) { settings.settings.meetings.lastLocale = locale } }
    }

    // MARK: Starting

    /// Shows the consent step. It asks again every time.
    func ask(_ request: MeetingStartRequest) {
        // One meeting at a time: the running one is what the person wants to see.
        if let live, live.isRunning {
            open(live.meetingID)
            return
        }
        let now = clock.now(), choices = desk.choices(for: request, at: now)
        consent = ConsentModel(request: request, services: services, settings: settings.settings, choices: choices) { [desk, clock] in
            desk.keepAsking(request, choices: $0, at: clock.now())
        }
        desk.keepAsking(request, choices: choices, at: now)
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
        guard let consent else { return }
        fillName()
        guard let id = await consent.toldEveryone() else { return }
        forgetConsent()
        // The wait may have been long, with a question of macOS in it. Closed by the person, the panel stays closed; folded
        // away for that question, it comes back by itself, and the area opens on the meeting going on.
        guard isOnScreen else { return }
        open(id)
        settle()
    }

    /// Without a name nobody can tell when the person is called. The one of the Mac is a good start, and the settings
    /// change it.
    private func fillName() {
        let name = accountName().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, settings.settings.general.userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        settings.settings.general.userName = name
    }

    func resume(_ live: LiveMeetingModel) async {
        guard await !live.resume(), isOnScreen else { return }
        back()
        ask(MeetingStartRequest())
        settle()
    }

    // MARK: Deleting

    /// Hides the meeting at once and deletes it when the chance to undo is gone.
    func delete(_ meeting: Meeting) {
        let id = meeting.id
        hidden.insert(id)
        desk.stopAnswer(about: id)
        desk.saw(id, in: notch)
        show(.undoable(L("Reunião apagada", "Meeting deleted"), symbol: "trash", undo: { [weak self] in self?.hidden.remove(id) }) { [self] in
            commitDeletion(of: id)
        })
        if case .meetings(id) = notch.state.route { back() }
    }

    private func commitDeletion(of id: UUID) {
        guard hidden.contains(id) else { return }
        desk.carryOut { [self] in
            do {
                try await services.meetings.delete(id: id)
                desk.forget(id)
            } catch {
                hidden.remove(id)
                show(.failure(error.localizedDescription))
            }
        }
    }
}
