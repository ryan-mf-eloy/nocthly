import Foundation
import NocthlyCore

/// Everything about one meeting while the controller works on it. Only touched by the controller's actor.
final class MeetingSession {
    enum Phase: Hashable {
        case preparing, listening
        /// The transcriber gave up. The meeting goes on, and starting again resumes it.
        case failed(MeetingProblem)
        /// No longer listening: storing, then writing the summary.
        case finishing
        /// The results could not all be written; the message stays on screen for a moment.
        case incomplete(MeetingProblem)
        case finished
    }

    let id: UUID
    var record: MeetingRecord
    var phase = Phase.preparing
    var progress: Double?
    var levels: [AudioSource: Float] = [:]

    // Problems by origin, so that each one is cleared by the thing that fixes it.
    var transcriberProblem: MeetingProblem?
    var languageProblem: MeetingProblem?
    var modelProblem: MeetingProblem?
    var storageProblem: MeetingProblem?
    var screenProblem: MeetingProblem?

    // Call
    var call: DetectedMeeting?
    /// The detector saw this call, so it can also tell when it ends.
    var didSeeCall = false
    /// When the call went away. Cleared if it comes back in time.
    var callLeftAt: Date?
    /// What was said after that. It only belongs to the meeting if the call comes back.
    var heardAfterCall: [TranscriptEvent] = []
    var people: MeetingPeople
    /// Of the glossary, and what corrects the transcript with them.
    var terms: [GlossaryTerm] = []
    var corrector = GlossaryCorrector()
    /// The calendar event was given or already looked for.
    var hasLookedForEvent = false
    /// The person said which event it is, or that it is none.
    var isEventChosen = false
    /// The name it began with, which is not one that the person gave.
    var givenTitle = ""

    // Transcript
    var assembler: TranscriptAssembler
    /// Seconds between the start of the meeting and the start of the current transcription.
    var offset: TimeInterval = 0
    var hasListened = false
    var isAnchored = false
    /// The meeting ended and the transcriber is delivering its last words.
    var isDraining = false
    /// Which transcription is the current one; a retry starts another.
    var run = 0
    /// What the others were told turns the audio into text.
    var engine: TranscriptionEngineID?
    /// What it is transcribed in, and what it is changing to.
    var language = ""
    var nextLanguage: LiveMeeting.NextLanguage?
    /// Settled paragraphs already in the repository.
    var storedCount = 0
    var unsavedInsights: Set<UUID> = []

    // Insights
    /// What the person took away, so that it is not found again.
    var dismissed: [MeetingInsight] = []
    /// Settled paragraphs the extractor has read.
    var analysedCount = 0
    var unreadableAnswers = 0

    var mentions: MentionDetector?

    // Screen
    let screen: ScreenWatcher
    var snapshots = LiveMeeting.Snapshots.waiting
    /// The person turned the images on or off for this meeting, and what the setting said then.
    var snapshotsChoice: (isOn: Bool, setting: Bool)?
    var hasKeptImages = false
    var screenFailures = 0
    var retriesScreenAt: Date?
    var looking: Task<Void, Never>?

    // Running work
    var creation: Task<Void, any Error>?
    var transcription: Task<Void, Never>?
    var loops: [Task<Void, Never>] = []
    var persistence: Task<Void, Never>?
    var needsPersisting = false
    var saving: Task<Void, Never>?
    /// Changes on their way to the repository: until they land, what is stored there is old.
    var pendingSaves = 0
    /// The last time the repository was read. One before it that ends later has something older.
    var readings = 0
    /// How many saves there were in all. One that began and ended during a reading leaves what was read out of date.
    var saves = 0
    /// Something changed in the repository while a save was on its way, so it was not read yet.
    var hasUnreadEdits = false
    var mentionCheck: Task<Void, Never>?
    var mentionWait: Task<Void, Never>?
    var answers: [UUID: Task<Void, Never>] = [:]
    /// Mentions whose answer could not be prepared.
    var unanswered: Set<UUID> = []
    var grace: Task<Void, Never>?
    var levelFlush: Task<Void, Never>?
    var lastLevelUpdate = Date.distantPast
    var closing: Task<Void, Never>?
    var finishing: Task<Void, Never>?

    init(record: MeetingRecord, people: MeetingPeople, screen: ScreenWatcher) {
        id = record.meeting.id
        self.record = record
        self.people = people
        self.screen = screen
        assembler = TranscriptAssembler(settled: record.segments)
        storedCount = record.segments.count
        mentions = MentionDetector(people: people)
    }

    var isIncomplete: Bool { if case .incomplete = phase { true } else { false } }

    /// The meeting still goes on, even if the transcriber failed.
    var isRunning: Bool {
        switch phase {
        case .preparing, .listening, .failed: true
        case .finishing, .incomplete, .finished: false
        }
    }

    var hasContent: Bool { !assembler.segments.isEmpty || !record.shots.isEmpty || !record.insights.isEmpty }

    var live: LiveMeeting {
        let status: LiveMeeting.Status = switch phase {
        case .preparing: .preparing(progress: progress)
        case .listening: .listening
        case .failed(let problem), .incomplete(let problem): .failed(message: problem.message)
        case .finishing, .finished: .finishing
        }
        return LiveMeeting(
            record: record, status: status, volatile: isRunning ? assembler.volatile : [:],
            levels: isRunning ? levels : [:],
            warning: (storageProblem ?? languageProblem ?? transcriberProblem ?? modelProblem ?? screenProblem)?.warning, unanswered: unanswered,
            snapshots: isRunning ? snapshots : .off, continued: isRunning ? assembler.continued : [:], app: call?.bundleID,
            nextLanguage: isRunning ? nextLanguage : nil
        )
    }

    /// Stops everything that listens or thinks. Storing goes on.
    func stopWork(keepingTranscription: Bool = false) {
        if !keepingTranscription { transcription?.cancel() }
        for loop in loops { loop.cancel() }
        loops = []
        looking?.cancel()
        mentionCheck?.cancel()
        mentionWait?.cancel()
        for answer in answers.values { answer.cancel() }
        answers = [:]
        grace?.cancel()
        grace = nil
        levelFlush?.cancel()
        levelFlush = nil
        levels = [:]
    }
}
