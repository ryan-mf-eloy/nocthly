import Foundation
import NocthlyCore

/// Assists one meeting at a time, from the moment a call is noticed until its summary is written.
///
/// The transcript is the part that must survive: a failing model, transcriber or disk degrades the meeting but
/// never ends it, and what was said is kept in a journal until it is in the repository.
public actor MeetingController: MeetingControlling {
    let transcriber: any MeetingTranscribing
    let detector: any MeetingDetecting
    let meetings: any MeetingsRepository
    let notes: any NotesRepository
    let projects: any ProjectsRepository
    let text: any TextGenerating
    let answerer: MeetingAnswerer
    let capture: any CaptureService
    let screenTools: MeetingScreenTools
    let calendar: any CalendarService
    let glossary: (any GlossaryRepository)?
    let settings: @Sendable () -> AppSettings
    let clock: any MeetingClock

    private nonisolated let liveState = MutexBox<LiveMeeting?>(nil)
    private nonisolated let liveBroadcaster = ChangeBroadcaster<LiveMeeting?>()
    nonisolated let mentionBroadcaster = ChangeBroadcaster<MeetingMention>()
    nonisolated let calls = CallBoard()

    /// The meeting on screen: running, or still being summarised.
    var current: MeetingSession?
    /// Every meeting whose results are being written, the one on screen included.
    var finishing: [UUID: MeetingSession] = [:]
    var rewrites: [UUID: Task<Void, any Error>] = [:]
    var isQuitting = false

    // Detection
    var detection: Task<Void, Never>?
    var detectionRun = 0
    var activeCall: DetectedMeeting?
    /// What the calendar and the last hour tell of it. `callLook` is the search, and `activeDetails` what it found.
    var callLook: Task<CallDetails, Never>?
    var activeDetails: CallDetails?
    var history = CallHistory()
    /// The call the user already decided about. It is not announced again.
    var answeredCall: DetectedMeeting?
    var answeredCallEndedAt: Date?

    /// Wait after the call ends, in case it was only a dropped connection.
    static let callEndGrace: Duration = .seconds(15)
    /// Longest wait for what was still being recognised when the meeting ended.
    static let lastWordsLimit: Duration = .seconds(6)
    static let levelInterval: TimeInterval = 0.1
    /// Longest wait for the names in the calendar before the transcriber starts without them.
    static let namesLimit: Duration = .milliseconds(300)
    static let insightInterval: Duration = .seconds(60)
    static let insightMinimum = 400
    /// Between two looks at the screen, and at whether the computer slept.
    static let watchInterval: Duration = .seconds(5)
    /// How long the message about a language that could not be used stays.
    static let languageNotice: Duration = .seconds(10)
    /// A meeting goes on after a sleep shorter than this.
    static let longestNap: Duration = .seconds(60)

    /// - Parameters:
    ///   - settings: `SettingsStore.reader`.
    ///   - glossary: what the recogniser should expect to hear, and what corrects what it wrote.
    ///   - answerer: runs a read-only agent turn. See `MeetingAnswerer`.
    public init(
        transcriber: any MeetingTranscribing, detector: any MeetingDetecting, meetings: any MeetingsRepository,
        notes: any NotesRepository, projects: any ProjectsRepository, text: any TextGenerating, capture: any CaptureService,
        screenTools: MeetingScreenTools, calendar: any CalendarService, glossary: (any GlossaryRepository)? = nil,
        settings: @escaping @Sendable () -> AppSettings, clock: any MeetingClock = SystemMeetingClock(), answerer: @escaping MeetingAnswerer
    ) {
        self.transcriber = transcriber
        self.detector = detector
        self.meetings = meetings
        self.notes = notes
        self.projects = projects
        self.text = text
        self.capture = capture
        self.screenTools = screenTools
        self.calendar = calendar
        self.glossary = glossary
        self.settings = settings
        self.clock = clock
        self.answerer = answerer
    }

    // MARK: Streams

    public nonisolated func live() -> AsyncStream<LiveMeeting?> {
        liveBroadcaster.stream(startingWith: liveState.withLock { $0 })
    }

    public nonisolated func mentions() -> AsyncStream<MeetingMention> { mentionBroadcaster.stream() }

    public nonisolated func detected() -> AsyncStream<DetectedMeeting?> {
        calls.stream { [weak self] in
            Task { await self?.updateDetection() }
        }
    }

    // MARK: Project

    public func suggestedProject(for meeting: DetectedMeeting?, event: CalendarEvent?) async -> UUID? {
        guard let past = try? await meetings.meetings(limit: Self.remembered) else { return nil }
        return Self.project(event: event, call: meeting ?? activeCall, by: ProjectGuess(past: past))
    }

    public func suggestedProjects(for events: [CalendarEvent]) async -> [CalendarEvent.ID: UUID]? {
        guard !events.isEmpty else { return [:] }
        guard let past = try? await meetings.meetings(limit: Self.remembered) else { return nil }
        let guess = ProjectGuess(past: past)
        return Dictionary(events.compactMap { event in Self.project(event: event, call: nil, by: guess).map { (event.id, $0) } }) { first, _ in first }
    }

    /// How many past meetings teach where the next one belongs.
    private static let remembered = 300

    private static func project(event: CalendarEvent?, call: DetectedMeeting?, by guess: ProjectGuess) -> UUID? {
        guess.project(for: .init(title: title(event: event, call: call), eventID: event?.id, attendees: event?.attendees ?? []))
    }

    public func setProject(_ id: UUID?) async {
        guard let session = current, session.record.meeting.projectID != id else { return }
        session.record.meeting.projectID = id
        publish(session)
        answerAgain(in: session)
        move(session, to: id)
        await readGlossary(of: session)
    }

    // MARK: Event

    public func suggestedEvent(for meeting: DetectedMeeting?) async -> CalendarEvent? {
        let now = clock.now()
        return EventMatcher.event(for: meeting ?? activeCall, in: await events(around: now, within: .seconds(2)), at: now)
    }

    public func link(to event: CalendarEvent?) async {
        guard let session = current else { return }
        guard session.isRunning else {
            // The summary is being written, and a copy from before it must not be saved over it.
            try? await meetings.link(session.id, to: event)
            return await readEdits(of: session)
        }
        // Also when it is what the app thinks now: an answer of the calendar on its way must not change it.
        session.hasLookedForEvent = true
        session.isEventChosen = true
        // A name just given is not one of the app. Something else may be reading or saving at the same time.
        for _ in 0..<3 {
            await flushSaves(session)
            await readEdits(of: session)
            if !session.hasUnreadEdits { break }
        }
        guard session.isRunning, session.record.meeting.event?.id != event?.id else { return }
        attach(event, to: session)
    }

    // MARK: Language

    public func setLanguage(_ locale: String) async -> Bool {
        guard let session = current, session.isRunning, session.engine?.asksLanguage ?? settings().meetings.engine.asksLanguage,
              (session.nextLanguage?.locale ?? session.language) != locale
        else { return true }
        session.languageProblem = nil
        guard session.phase == .listening else {
            // Nothing is being heard, so there is nothing to wait for. The one that failed may have been why.
            let before = session.language
            speak(locale, in: session)
            if case .failed = session.phase {
                beginTranscription(session)
                return true
            }
            // Without a run yet, this does nothing and the request takes the new one.
            return await change(session, to: locale, from: before)
        }
        session.nextLanguage = .init(locale: locale)
        publish(session)
        return await change(session, to: locale)
    }

    /// - Parameter before: the language to go back to, when `locale` counted before it was ready.
    private func change(_ session: MeetingSession, to locale: String, from before: String? = nil) async -> Bool {
        let id = session.id
        let isStillWanted = { session.isRunning && (before == nil ? session.nextLanguage?.locale : session.language) == locale }
        do {
            try await transcriber.setLanguage(locale) { [weak self] progress in
                Task { await self?.report(progress, of: locale, in: id) }
            }
            guard isStillWanted() else { return false }
            guard before == nil else { return true }
            session.nextLanguage = nil
            speak(locale, in: session)
            return true
        } catch {
            // Another one was chosen meanwhile.
            guard isStillWanted() else { return false }
            session.nextLanguage = nil
            if let before { speak(before, in: session) }
            session.languageProblem = .transcription(error)
            publish(session)
            try? await clock.sleep(for: Self.languageNotice)
            guard session.languageProblem != nil else { return false }
            session.languageProblem = nil
            publish(session)
            return false
        }
    }

    private func report(_ progress: Double?, of locale: String, in id: UUID) {
        guard let session = current, session.id == id, session.nextLanguage?.locale == locale, session.nextLanguage?.progress != progress else { return }
        session.nextLanguage?.progress = progress
        publish(session)
    }

    /// From here on it is in this language, also for the summary.
    private func speak(_ locale: String, in session: MeetingSession) {
        session.language = locale
        session.record.meeting.language = locale
        save(session.record.meeting, of: session)
        publish(session)
    }

    // MARK: Start

    public func prepareToListen() async {
        // Whatever is going on already has its engine.
        guard current?.isRunning != true else { return }
        let preferences = settings()
        await transcriber.warmUp(
            TranscriptionRequest(appBundleID: nil, locale: preferences.meetingLanguage, engine: preferences.meetings.engine)
        )
    }

    /// Starts assisting, or resumes the running meeting when its transcription had failed. Returns as soon as the
    /// meeting exists; what follows is reported by `live()`.
    ///
    /// Without a detected call it adopts the one the detector sees, if any, and otherwise listens to all system audio.
    /// While a transcription is down it only means "go on": another meeting is one whose participants were not told.
    /// Without an event it looks for one in the calendar.
    @discardableResult
    public func start(_ meeting: DetectedMeeting?, event: CalendarEvent?, project: UUID?) async throws -> UUID {
        isQuitting = false
        // Whoever starts it may only know the browser.
        let known = event ?? (meeting?.bundleID == activeCall?.bundleID ? activeDetails?.event : nil)
        let call = meeting?.named(by: known) ?? activeDetails?.call ?? activeCall
        if let session = current {
            switch session.phase {
            case .preparing, .listening:
                return session.id
            case .failed where meeting == nil || session.call == nil || session.call?.bundleID == meeting?.bundleID:
                beginTranscription(session)
                return session.id
            case .failed:
                await end(session)
            case .incomplete:
                session.finishing?.cancel()
            case .finishing, .finished:
                // The microphone has to be free first. Its summary goes on in the background.
                await session.closing?.value
            }
        }
        // Another start may have won while the previous meeting was being closed.
        if let session = current, session.isRunning { return session.id }

        let preferences = settings()
        let info = Meeting(
            title: Self.title(event: event, call: call), appName: call?.appName ?? "", startedAt: clock.now(),
            attendees: event?.attendees ?? [], event: event.map(LinkedEvent.init),
            language: preferences.meetings.engine.asksLanguage ? preferences.meetingLanguage : nil, projectID: project
        )
        let session = MeetingSession(
            record: MeetingRecord(meeting: info), people: MeetingPeople(settings: preferences, attendees: info.attendees),
            screen: ScreenWatcher(meetingID: info.id, capture: capture, meetings: meetings, tools: screenTools)
        )
        session.call = call
        session.givenTitle = info.title
        session.language = preferences.meetingLanguage
        session.snapshots = preferences.meetings.capturesSharedScreen ? .waiting : .off
        session.hasLookedForEvent = event != nil
        session.didSeeCall = call != nil && call?.bundleID == activeCall?.bundleID
        let creation = Task { [meetings] in try await meetings.save(info) }
        session.creation = creation
        current = session
        answeredCall = call
        answeredCallEndedAt = nil
        publish(session)
        updateDetection()

        do {
            try await creation.value
        } catch {
            guard session.isRunning else { throw error }
            session.phase = .finished
            retire(session)
            throw error
        }
        // Stopped before it began.
        guard session.isRunning else { throw CancellationError() }
        beginTranscription(session)
        return session.id
    }

    private static func title(event: CalendarEvent?, call: DetectedMeeting?) -> String {
        for title in [event?.title, call?.title] {
            let title = SpeechText.tidy(title ?? "")
            if !title.isEmpty { return title }
        }
        return Meeting.untitled(in: call?.appName ?? "")
    }

    // MARK: Stop

    /// Stops listening. Returns when the transcript is stored; the summary goes on in the background and `live()`
    /// turns `nil` when it is done. Safe in any state: after the end it dismisses the message about a failure.
    public func stop() async {
        guard let session = current else { return }
        if session.isIncomplete {
            session.finishing?.cancel()
            await session.finishing?.value
        } else {
            await end(session)
        }
    }

    /// For when the app quits: stores the transcript and leaves the summary for `recover()` at the next launch.
    public func shutdown() async {
        isQuitting = true
        detection?.cancel()
        detection = nil
        detectionRun += 1
        for rewrite in rewrites.values { rewrite.cancel() }
        let open = finishing.values.map { $0 } + (current.map { [$0] } ?? [])
        for session in open {
            session.finishing?.cancel()
            if session.isRunning { await end(session, summarizes: false) }
            await session.closing?.value
            await session.finishing?.value
        }
    }

    // MARK: State

    func elapsed(_ session: MeetingSession) -> TimeInterval {
        max(0, clock.now().timeIntervalSince(session.record.meeting.startedAt))
    }

    func elapsedReader(_ session: MeetingSession) -> @Sendable () -> TimeInterval {
        let start = session.record.meeting.startedAt
        return { [clock] in max(0, clock.now().timeIntervalSince(start)) }
    }

    func publish(_ session: MeetingSession) {
        guard current === session else { return }
        let live = session.phase == .finished ? nil : session.live
        liveState.withLock { $0 = live }
        liveBroadcaster.send(live)
    }

    /// Takes a finished meeting off the screen.
    func retire(_ session: MeetingSession) {
        finishing[session.id] = nil
        guard current === session else { return }
        publish(session)
        current = nil
        updateDetection()
        announceCall()
    }
}
