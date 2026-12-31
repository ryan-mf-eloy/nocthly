import Foundation

/// The meeting being assisted right now, as the UI sees it.
public struct LiveMeeting: Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        case preparing(progress: Double?)
        case listening
        /// Writing the summary after the call ended.
        case finishing
        case failed(message: String)
    }

    /// The images taken by themselves of what the others share.
    public enum Snapshots: Hashable, Sendable {
        /// Turned off, in the settings or for this meeting.
        case off
        /// Nobody is sharing, or the person is: their own screen is never kept.
        case waiting
        case taking
        /// The meeting is not on screen, so there is nothing to see.
        case paused
        /// macOS does not let the app see the screen.
        case notAllowed
    }

    public var record: MeetingRecord
    public var status: Status
    public var snapshots: Snapshots
    /// Text still being recognised, per source.
    public var volatile: [AudioSource: String]
    /// The paragraph each of those texts goes on, by its id. The others begin one.
    public var continued: [AudioSource: UUID]
    public var levels: [AudioSource: Float]
    public var warning: MeetingWarning?
    /// Mentions, by insight, for which no answer could be prepared.
    public var unanswered: Set<UUID>
    /// Bundle id of the app the call is in. `nil` when no call was noticed.
    public var app: String?
    /// The language it is changing to. What is said meanwhile is still heard in the one of `record.meeting`.
    public var nextLanguage: NextLanguage?

    public struct NextLanguage: Hashable, Sendable {
        public var locale: String
        /// Of a download. `nil` when there is none, or before it begins.
        public var progress: Double?
        public init(locale: String, progress: Double? = nil) {
            self.locale = locale
            self.progress = progress
        }
    }

    public init(
        record: MeetingRecord, status: Status, volatile: [AudioSource: String] = [:],
        levels: [AudioSource: Float] = [:], warning: MeetingWarning? = nil, unanswered: Set<UUID> = [],
        snapshots: Snapshots = .off, continued: [AudioSource: UUID] = [:], app: String? = nil,
        nextLanguage: NextLanguage? = nil
    ) {
        self.record = record
        self.status = status
        self.volatile = volatile
        self.continued = continued
        self.levels = levels
        self.warning = warning
        self.unanswered = unanswered
        self.snapshots = snapshots
        self.app = app
        self.nextLanguage = nextLanguage
    }
}

/// Someone called the user in the meeting.
public struct MeetingMention: Hashable, Sendable {
    public var meetingID: UUID
    /// What was asked.
    public var question: String
    /// The insight that will hold the suggested answer.
    public var insight: MeetingInsight
    /// No answer could be prepared, so the insight stays without one.
    public var isUnanswered: Bool
    public init(meetingID: UUID, question: String, insight: MeetingInsight, isUnanswered: Bool = false) {
        self.meetingID = meetingID
        self.question = question
        self.insight = insight
        self.isUnanswered = isUnanswered
    }
}

public protocol MeetingControlling: Sendable {
    /// Current value first, then every change. `nil` when no meeting is running.
    func live() -> AsyncStream<LiveMeeting?>
    /// Emitted when the call is noticed and again when the suggested answer is ready, or could not be prepared.
    func mentions() -> AsyncStream<MeetingMention>
    /// Calls the detector noticed and the user has not answered about yet; `nil` when the call ends. It also tells them
    /// when only `collapsesWhenCallStarts` is on: whoever offers to assist looks at `detectsMeetings` first.
    func detected() -> AsyncStream<DetectedMeeting?>
    /// What else is known of the call that `detected()` tells of. It looks in the calendar, for a second at most.
    func details(of call: DetectedMeeting) async -> CallDetails
    /// Whether somebody may be seeing this screen now: a meeting is being assisted or a call was noticed, whatever the
    /// user answered about it. Ask before opening a window of macOS, which screen sharing shows.
    func isInCall() async -> Bool
    /// The project such a meeting belongs to, from the ones before it. `nil` when nothing says.
    func suggestedProject(for meeting: DetectedMeeting?, event: CalendarEvent?) async -> UUID?
    /// The same for a whole list. What nobody can place is left out, and `nil` when the meetings before them cannot be
    /// read: then any of the events may be of another project.
    func suggestedProjects(for events: [CalendarEvent]) async -> [CalendarEvent.ID: UUID]?
    /// The event of the calendar that a call, or a meeting that begins now without one, seems to belong to. `nil` when there
    /// is none, or nobody can tell which.
    func suggestedEvent(for meeting: DetectedMeeting?) async -> CalendarEvent?
    /// Gets ready while the person is still being asked, so that the first words come at once. Hears nothing. For
    /// `.task` of the screen that asks: it ends with the task.
    func prepareToListen() async
    /// Starts assisting. The UI must have the user's consent confirmation before calling this.
    @discardableResult
    func start(_ meeting: DetectedMeeting?, event: CalendarEvent?, project: UUID?) async throws -> UUID
    /// Moves the running meeting to another project, at once also for the answers it suggests.
    func setProject(_ id: UUID?) async
    /// The person says which event the running meeting is, or that it is none. From here on the app does not look for one.
    func link(to event: CalendarEvent?) async
    /// Goes on in another language, for both sides of the running meeting. What was not understood yet is heard again in it.
    /// The engines that hear any language do not change.
    /// - Returns: `false` when it could not be used, and the one before goes on.
    @discardableResult
    func setLanguage(_ locale: String) async -> Bool
    func stop() async
    /// Saves an image of the meeting window, or of the user's own shared screen.
    func takeShot() async throws
    /// Turns the automatic images on or off, for this meeting only.
    func setSnapshots(_ isOn: Bool) async
    /// Answers from the transcript, images and connections of a running or past meeting. Streams the text so far.
    func ask(_ question: String, about meetingID: UUID) -> AsyncThrowingStream<String, any Error>
    /// Writes the summary again.
    func summarize(meetingID: UUID) async throws
}

extension MeetingControlling {
    public func details(of call: DetectedMeeting) async -> CallDetails { CallDetails(call: call) }
    public func suggestedProject(for meeting: DetectedMeeting?, event: CalendarEvent?) async -> UUID? { nil }
    public func suggestedProjects(for events: [CalendarEvent]) async -> [CalendarEvent.ID: UUID]? {
        var projects: [CalendarEvent.ID: UUID] = [:]
        for event in events { projects[event.id] = await suggestedProject(for: nil, event: event) }
        return projects
    }
    public func setProject(_ id: UUID?) async {}
    public func suggestedEvent(for meeting: DetectedMeeting?) async -> CalendarEvent? { nil }
    public func link(to event: CalendarEvent?) async {}
    public func setLanguage(_ locale: String) async -> Bool { true }
    public func prepareToListen() async {}

    /// Leaves out the events of other projects, as the meetings before them tell. One that nobody can place stays: it
    /// goes into the project in use if the person assists it.
    /// - Parameter project: `nil` leaves everything.
    public func events(_ events: [CalendarEvent], in project: UUID?) async -> [CalendarEvent] {
        guard let project else { return events }
        guard let suggested = await suggestedProjects(for: events) else { return [] }
        return events.filter { suggested[$0.id].map { $0 == project } ?? true }
    }

    public func setSnapshots(_ isOn: Bool) async {}

    public func isInCall() async -> Bool {
        for await meeting in live() {
            if meeting != nil { return true }
            break
        }
        for await call in detected() { return call != nil }
        return false
    }
}
