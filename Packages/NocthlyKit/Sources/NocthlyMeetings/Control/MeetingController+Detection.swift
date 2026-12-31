import Foundation
import NocthlyCore

extension MeetingController {
    /// Listens to the detector only while somebody needs it: a listener of `detected()`, or a running meeting that
    /// has to know when its call ends. Call it when `AppSettings.noticesCalls` changes.
    public func updateDetection() {
        let isWatched = calls.hasListeners && settings().noticesCalls
        let isNeeded = isWatched || current?.isRunning == true
        if isNeeded, detection == nil {
            detectionRun += 1
            let run = detectionRun
            detection = Task {
                for await call in detector.meetings() {
                    guard detectionRun == run else { return }
                    callChanged(call)
                }
                // The detector gave up; the next need starts it again.
                if detectionRun == run { detection = nil }
            }
        } else if !isNeeded, let running = detection {
            running.cancel()
            detection = nil
            detectionRun += 1
            setActiveCall(nil)
        }
        announceCall()
    }

    private func setActiveCall(_ call: DetectedMeeting?) {
        activeCall = call
        activeDetails = nil
        history.leave(at: clock.now())
        guard let call else { return }
        let previous = callLook
        callLook = Task {
            // One at a time, or the history would be told of them in another order.
            _ = await previous?.value
            let details = await look(into: call)
            guard activeCall == call else {
                history.leave(at: clock.now())
                return details
            }
            activeDetails = details
            nameApp(by: details)
            return details
        }
    }

    public func details(of call: DetectedMeeting) async -> CallDetails {
        guard call == activeCall, let callLook else { return CallDetails(call: call) }
        let details = await callLook.value
        return call == activeCall ? activeDetails ?? details : details
    }

    private func look(into call: DetectedMeeting) async -> CallDetails {
        let now = clock.now()
        let event = await event(of: call, at: now, within: .seconds(1))
        if event == nil { lookAgain(into: call, at: now) }
        return CallDetails(call: call.named(by: event), event: event, isReturning: history.arrive(call, event: event, at: now))
    }

    /// An account can take longer than a notice waits. What it says then still names the call, and keeps it from being taken
    /// for another one when it drops and comes back.
    private func lookAgain(into call: DetectedMeeting, at now: Date) {
        Task {
            guard let event = await event(of: call, at: now, within: .seconds(20)), activeCall == nil || activeCall == call else { return }
            history.learn(event, of: call)
            guard activeCall == call, let known = activeDetails, known.event == nil else { return }
            let details = CallDetails(call: call.named(by: event), event: event, isReturning: known.isReturning)
            activeDetails = details
            nameApp(by: details)
        }
    }

    private func event(of call: DetectedMeeting, at now: Date, within limit: Duration) async -> CalendarEvent? {
        let events = await events(around: now, within: limit).filter { EventMatcher.isCertain($0, for: call) }
        return EventMatcher.event(for: call, in: events, at: now)
    }

    /// A slow or forbidden calendar has nothing to tell.
    func events(around now: Date, within limit: Duration) async -> [CalendarEvent] {
        let events = try? await withDeadline(limit, clock: clock) { [calendar] in
            try await calendar.events(
                from: now.addingTimeInterval(-EventMatcher.late - 12 * 3600), to: now.addingTimeInterval(EventMatcher.early),
                // Before the limit, or what the quick accounts said would be lost with the slow one.
                patience: limit * 0.7
            )
        }
        return events ?? []
    }

    /// The meeting may have begun before its call was noticed, or before anybody knew whose page it is.
    private func nameApp(by details: CallDetails) {
        guard let session = current, session.isRunning, session.call?.bundleID == details.call.bundleID,
              session.record.meeting.appName != details.call.appName, !MeetingLink.isService(session.record.meeting.appName)
        else { return }
        session.record.meeting.appName = details.call.appName
        save(session.record.meeting, of: session)
        publish(session)
    }

    private func callChanged(_ call: DetectedMeeting?) {
        setActiveCall(call)
        if let call {
            // Started by hand before the call was noticed: this is the call.
            if let session = current, session.isRunning, session.call == nil {
                session.call = call
                answeredCall = call
                answeredCallEndedAt = nil
            }
            // A call that drops and comes back is still the one the user answered about.
            let isKnown = answeredCall.map { known in
                guard let endedAt = answeredCallEndedAt else { return known.bundleID == call.bundleID }
                return clock.now().timeIntervalSince(endedAt) < Self.callEndGrace.seconds && Self.isSame(call, as: known)
            }
            if isKnown == true { answeredCallEndedAt = nil } else { answeredCall = nil }
        } else if answeredCall != nil, answeredCallEndedAt == nil {
            answeredCallEndedAt = clock.now()
        }
        watchForEnd(call)
        announceCall()
    }

    /// `async` like the default one, which an asynchronous caller would get instead of this.
    public func isInCall() async -> Bool { activeCall != nil || current != nil }

    /// Offers the call unless a meeting is already running or the user already decided about it.
    func announceCall() {
        let isFree = current?.isRunning != true
        let isNew = answeredCall?.bundleID != activeCall?.bundleID
        calls.show(settings().noticesCalls && isFree && isNew ? activeCall : nil)
    }

    /// Ends the meeting when its call is gone for longer than the grace period.
    private func watchForEnd(_ call: DetectedMeeting?) {
        guard let session = current, session.isRunning, let expected = session.call?.bundleID else { return }
        if let call, call.bundleID == expected {
            session.didSeeCall = true
            session.grace?.cancel()
            session.grace = nil
            guard session.callLeftAt != nil else { return }
            if let known = session.call, !Self.isSame(call, as: known) {
                Task { await end(session) }
            } else {
                takeBack(session)
            }
        } else if session.didSeeCall, session.grace == nil {
            session.callLeftAt = clock.now()
            session.grace = Task {
                try? await clock.sleep(for: Self.callEndGrace)
                guard !Task.isCancelled, session.isRunning else { return }
                session.grace = nil
                await end(session)
            }
        }
    }

    /// After a gap, a call with another name is another meeting, and nobody told its participants. Many calls have no name.
    private static func isSame(_ call: DetectedMeeting, as known: DetectedMeeting) -> Bool {
        guard call.bundleID == known.bundleID else { return false }
        let titles = [call.title, known.title].map { SpeechText.fold(SpeechText.tidy($0 ?? "")) }
        return titles.contains("") || titles[0] == titles[1]
    }
}

extension Duration {
    var seconds: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
