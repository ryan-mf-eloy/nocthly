import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

/// Time that only moves when a test says so.
final class ManualClock: MeetingClock {
    private struct Sleeper: Sendable {
        var id: UUID
        var deadline: Date
        var continuation: CheckedContinuation<Void, any Error>
    }

    private struct State: Sendable {
        var now: Date
        var asleep = Duration.zero
        var sleepers: [Sleeper] = []
    }

    private let state: MutexBox<State>

    init(_ now: Date = Date(timeIntervalSince1970: 1_800_000_000)) { state = MutexBox(State(now: now)) }

    func now() -> Date { state.withLock { $0.now } }
    func timeAsleep() -> Duration { state.withLock { $0.asleep } }

    /// The lid is closed and opened again: everything that was due wakes up then.
    func sleepMac(for seconds: TimeInterval) async {
        state.withLock {
            $0.now += seconds
            $0.asleep += .seconds(seconds)
        }
        await advance(by: 0)
    }

    func sleep(for duration: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                state.withLock {
                    $0.sleepers.append(Sleeper(id: id, deadline: $0.now.addingTimeInterval(duration.seconds), continuation: continuation))
                }
                // Cancellation may have fired before the sleeper was there to be found.
                if Task.isCancelled { cancel(id) }
            }
        } onCancel: {
            cancel(id)
        }
    }

    private func cancel(_ id: UUID) {
        let sleeper = state.withLock { state -> Sleeper? in
            guard let index = state.sleepers.firstIndex(where: { $0.id == id }) else { return nil }
            return state.sleepers.remove(at: index)
        }
        sleeper?.continuation.resume(throwing: CancellationError())
    }

    /// Moves the time, waking sleepers in order and letting each one run before the next.
    func advance(by seconds: TimeInterval) async {
        let target = now().addingTimeInterval(seconds)
        while true {
            let due = state.withLock { state -> Sleeper? in
                guard let index = state.sleepers.indices.min(by: { state.sleepers[$0].deadline < state.sleepers[$1].deadline }),
                      state.sleepers[index].deadline <= target.addingTimeInterval(0.000_1) else { return nil }
                let sleeper = state.sleepers.remove(at: index)
                state.now = max(state.now, sleeper.deadline)
                return sleeper
            }
            guard let due else { break }
            due.continuation.resume()
            try? await Task.sleep(for: .milliseconds(2))
        }
        state.withLock { $0.now = max($0.now, target) }
    }

    /// Whether something will wake up this many seconds from now.
    func hasSleeper(in seconds: TimeInterval) -> Bool {
        state.withLock { state in
            state.sleepers.contains { abs($0.deadline.timeIntervalSince(state.now) - seconds) < 0.01 }
        }
    }

    func waitForSleeper(in seconds: TimeInterval, _ location: SourceLocation = #_sourceLocation) async {
        await eventually("a sleeper in \(seconds) s", location) { self.hasSleeper(in: seconds) }
    }
}

/// Polls until the condition holds. Fails after twenty seconds, which only a broken test reaches.
func eventually(
    _ what: String, _ location: SourceLocation = #_sourceLocation, _ condition: () async throws -> Bool
) async rethrows {
    let start = ContinuousClock.now
    var looks = 0
    // On a busy machine seconds go by between two looks.
    while looks < 200 || ContinuousClock.now - start < .seconds(20) {
        if try await condition() { return }
        looks += 1
        try? await Task.sleep(for: .milliseconds(2))
    }
    Issue.record("Timed out waiting for \(what)", sourceLocation: location)
}
