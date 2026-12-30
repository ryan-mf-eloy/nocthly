import Foundation
import NocthlyCore

extension MeetingController {
    /// Listens to the detector only while somebody needs it: a listener of `detected()`, or a running meeting that
    /// has to know when its call ends. Call it when `AppSettings.meetings.detectsMeetings` changes.
    public func updateDetection() {
        let isWatched = calls.hasListeners && settings().meetings.detectsMeetings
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
            activeCall = nil
        }
        announceCall()
    }

    private func callChanged(_ call: DetectedMeeting?) {
        activeCall = call
        if let call {
            // Started by hand before the call was noticed: this is the call.
            if let session = current, session.isRunning, session.call == nil {
                session.call = call
                answeredCall = call
                answeredCallEndedAt = nil
            }
            // A call that drops and comes back is still the one the user answered about.
            let isSameApp = answeredCall?.bundleID == call.bundleID
            let isBackInTime = answeredCallEndedAt.map { clock.now().timeIntervalSince($0) < Self.callEndGrace.seconds } ?? true
            if isSameApp, isBackInTime { answeredCallEndedAt = nil } else { answeredCall = nil }
        } else if answeredCall != nil, answeredCallEndedAt == nil {
            answeredCallEndedAt = clock.now()
        }
        watchForEnd(call)
        announceCall()
    }

    /// Offers the call unless a meeting is already running or the user already decided about it.
    func announceCall() {
        let isFree = current?.isRunning != true
        let isNew = answeredCall?.bundleID != activeCall?.bundleID
        calls.show(settings().meetings.detectsMeetings && isFree && isNew ? activeCall : nil)
    }

    /// Ends the meeting when its call is gone for longer than the grace period.
    private func watchForEnd(_ call: DetectedMeeting?) {
        guard let session = current, session.isRunning, let expected = session.call?.bundleID else { return }
        if call?.bundleID == expected {
            session.didSeeCall = true
            session.grace?.cancel()
            session.grace = nil
        } else if session.didSeeCall, session.grace == nil {
            let endedAt = clock.now()
            session.grace = Task {
                try? await clock.sleep(for: Self.callEndGrace)
                guard !Task.isCancelled, session.isRunning else { return }
                session.grace = nil
                await end(session, at: endedAt)
            }
        }
    }
}

extension Duration {
    var seconds: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
