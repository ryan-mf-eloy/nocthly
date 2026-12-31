import Foundation
import NocthlyCore

/// Images of the meeting: those that take themselves, and those the person asks for.
extension MeetingController {
    /// Looks in a row that may fail before the state says so.
    private static let toleratedFailures = 3
    /// Between attempts once it says so. Nothing changes by insisting.
    private static let retryInterval: TimeInterval = 60

    public func takeShot() async throws {
        guard let session = current, session.isRunning else { throw MeetingError.noRunningMeeting }
        try? await session.creation?.value
        let shot = try await session.screen.captureNow(subject(of: session), elapsed: elapsedReader(session))
        session.screenFailures = 0
        session.retriesScreenAt = nil
        session.screenProblem = nil
        add(shot, to: session)
    }

    /// Turns the automatic images on or off for the meeting in progress.
    public func setSnapshots(_ isOn: Bool) async {
        guard let session = current, session.isRunning else { return }
        session.snapshotsChoice = (isOn, settings().meetings.capturesSharedScreen)
        session.retriesScreenAt = nil
        if !isOn {
            session.looking?.cancel()
            await session.looking?.value
        }
        await look(session)
    }

    /// What was decided for this meeting, until the setting changes: that is a newer decision.
    func wantsSnapshots(_ session: MeetingSession) -> Bool {
        let setting = settings().meetings.capturesSharedScreen
        guard let choice = session.snapshotsChoice, choice.setting == setting else { return setting }
        return choice.isOn
    }

    /// Looks at the screen once. Never two at a time.
    func look(_ session: MeetingSession) async {
        guard wantsSnapshots(session) else {
            session.screenFailures = 0
            return show(.off, in: session)
        }
        guard session.looking == nil else { return }
        let looking = Task {
            await lookOnce(session)
            session.looking = nil
        }
        session.looking = looking
        await looking.value
    }

    private func lookOnce(_ session: MeetingSession) async {
        guard await screenTools.canSee() else {
            guard !Task.isCancelled else { return }
            // Images are an extra. Nobody hears about them unless they were being taken and stopped.
            session.screenFailures += 1
            let hasStopped = session.hasKeptImages && session.screenFailures >= Self.toleratedFailures
            return show(.notAllowed, problem: hasStopped ? .screen : nil, in: session)
        }
        guard !Task.isCancelled else { return }
        guard session.phase == .listening, session.callLeftAt == nil else { return show(.waiting, in: session) }
        if let retry = session.retriesScreenAt, clock.now() < retry { return }
        do {
            let look = try await session.screen.look(at: subject(of: session), elapsed: elapsedReader(session))
            // Kept, even if the meeting ended meanwhile: the file is already there.
            if let shot = look.shot { add(shot, to: session) }
            guard !Task.isCancelled else { return }
            session.screenFailures = 0
            session.retriesScreenAt = nil
            if look.snapshots == .taking { session.hasKeptImages = true }
            show(look.snapshots, in: session)
        } catch {
            guard !Task.isCancelled else { return }
            session.screenFailures += 1
            guard session.screenFailures >= Self.toleratedFailures else { return }
            session.retriesScreenAt = clock.now().addingTimeInterval(Self.retryInterval)
            show(.paused, problem: session.hasKeptImages ? .screen : nil, in: session)
        }
    }

    private func show(_ snapshots: LiveMeeting.Snapshots, problem: MeetingProblem? = nil, in session: MeetingSession) {
        guard session.snapshots != snapshots || session.screenProblem != problem else { return }
        session.snapshots = snapshots
        session.screenProblem = problem
        publish(session)
    }

    private func subject(of session: MeetingSession) -> ScreenWatcher.Subject {
        ScreenWatcher.Subject(
            bundleID: session.call?.bundleID, title: session.call?.title ?? session.record.meeting.title,
            people: [session.people.userName] + session.people.aliases + session.people.attendees
        )
    }

    private func add(_ shot: MeetingShot, to session: MeetingSession) {
        session.record.shots.append(shot)
        session.record.shots.sort { $0.time < $1.time }
        publish(session)
    }
}
