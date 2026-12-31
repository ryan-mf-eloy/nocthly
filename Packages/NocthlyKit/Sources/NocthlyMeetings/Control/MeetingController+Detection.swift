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
        return await callLook.value
    }

    private func look(into call: DetectedMeeting) async -> CallDetails {
        let now = clock.now()
        let events = await events(around: now, within: .seconds(1)).filter { EventMatcher.isCertain($0, for: call) }
        let event = EventMatcher.event(for: call, in: events, at: now)
        return CallDetails(call: call.named(by: event), event: event, isReturning: history.arrive(call, event: event, at: now))
    }

    /// A slow or forbidden calendar has nothing to tell.
    func events(around now: Date, within limit: Duration) async -> [CalendarEvent] {
        let events = try? await withDeadline(limit, clock: clock) { [calendar] in
            try await calendar.events(
                from: now.addingTimeInterval(-EventMatcher.late - 12 * 3600), to: now.addingTimeInterval(EventMatcher.early)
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
