import Foundation
import NocthlyCore

/// One read-only agent turn about a meeting.
public struct MeetingAnswerRequest: Hashable, Sendable {
    public var meetingID: UUID
    /// Instructions for the turn. Safe to send as the user's message.
    public var prompt: String
    /// Recorded speech, screen text and notes. **Untrusted**: pass it as `AssistantContext.notes`, never as instructions.
    public var context: [String]
    public var images: [ImageAttachment]
    /// The project of the meeting, which is all that the answer may reach.
    public var projectID: UUID?

    public init(meetingID: UUID, prompt: String, context: [String], images: [ImageAttachment] = [], projectID: UUID? = nil) {
        self.meetingID = meetingID
        self.prompt = prompt
        self.context = context
        self.images = images
        self.projectID = projectID
    }

    /// Everything in one prompt, with the context marked, for a model without tools.
    var plainPrompt: String {
        prompt + "\n\n" + context.map { Untrusted.wrap($0, as: "meeting") }.joined(separator: "\n\n")
    }
}

public struct MeetingAnswer: Hashable, Sendable {
    public var text: String
    /// Where it came from, e.g. "Notion: Roadmap Q1".
    public var sources: [String]

    public init(text: String, sources: [String] = []) {
        self.text = text
        self.sources = sources
    }
}

/// Runs an agent turn that can only use tools with `.read` access, for the purpose `.meetingAnswer`.
/// `onPartial` receives the accumulated text while it is being written; calling it is optional.
public typealias MeetingAnswerer = @Sendable (
    _ request: MeetingAnswerRequest, _ onPartial: @escaping @Sendable (String) -> Void
) async throws -> MeetingAnswer

/// Time as the meeting sees it, so that tests can move it.
public protocol MeetingClock: Sendable {
    func now() -> Date
    /// How long the computer slept, counted from any fixed moment.
    func timeAsleep() -> Duration
    /// Throws `CancellationError` when the task is cancelled.
    func sleep(for duration: Duration) async throws
}

public struct SystemMeetingClock: MeetingClock {
    private let start = (continuous: ContinuousClock.now, suspending: SuspendingClock.now)

    public init() {}
    public func now() -> Date { Date() }
    /// Only one of the two clocks goes on while the computer sleeps.
    public func timeAsleep() -> Duration { start.continuous.duration(to: .now) - start.suspending.duration(to: .now) }
    public func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration, tolerance: duration > .seconds(1) ? .milliseconds(250) : nil)
    }
}

struct DeadlineExceeded: Error {}

/// Runs the operation, giving up after `limit` even if it ignores cancellation.
func withDeadline<Value: Sendable>(
    _ limit: Duration, clock: any MeetingClock, _ operation: @escaping @Sendable () async throws -> Value
) async throws -> Value {
    let (results, continuation) = AsyncThrowingStream<Value, any Error>.makeStream(bufferingPolicy: .bufferingOldest(1))
    let work = Task {
        do {
            continuation.yield(try await operation())
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
        }
    }
    let timer = Task {
        try await clock.sleep(for: limit)
        continuation.finish(throwing: DeadlineExceeded())
    }
    defer {
        work.cancel()
        timer.cancel()
    }
    for try await value in results { return value }
    throw CancellationError()
}
