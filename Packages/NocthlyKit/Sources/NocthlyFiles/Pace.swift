import Foundation
import NocthlyCore

/// How long a reading may still take. Readers ask it often, so that a file made to be slow ends like any other.
struct Pace: Sendable {
    private let end: ContinuousClock.Instant?

    init(_ limit: Duration? = nil) { end = limit.map { .now + $0 } }

    var isOver: Bool { end.map { $0 < .now } ?? false }

    func check() throws {
        try Task.checkCancellation()
        if isOver { throw FileReadingError.tooSlow }
    }

    /// Waits for work that may never come back, such as a system framework inside a broken file, and stops waiting at the limit or when
    /// nobody wants it any more.
    static func within<Value: Sendable>(_ limit: Duration?, _ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let (results, continuation) = AsyncStream.makeStream(of: Result<Value, any Error>.self)
        let task = Task(priority: .userInitiated) {
            do { continuation.yield(.success(try await work())) } catch { continuation.yield(.failure(error)) }
        }
        let clock = limit.map { limit in
            Task {
                try await Task.sleep(for: limit)
                continuation.yield(.failure(FileReadingError.tooSlow))
            }
        }
        defer {
            task.cancel()
            clock?.cancel()
        }
        // Ends without a result when the one who waits is cancelled.
        for await result in results { return try result.get() }
        throw CancellationError()
    }
}

/// Work that takes much of the Mac, done one at a time and in the order it came.
final class Turns: Sendable {
    private let last = MutexBox<Task<Void, Never>?>(nil)

    func take<Value: Sendable>(_ work: @Sendable () async throws -> Value) async throws -> Value {
        let (isOver, end) = AsyncStream.makeStream(of: Never.self)
        let before = last.withLock { last in
            let before = last
            // Waits for who came before too, or one that gives up while it waits would let the next one in too early.
            last = Task {
                await before?.value
                for await _ in isOver {}
            }
            return before
        }
        defer { end.finish() }
        if let before { try await Pace.within(nil) { await before.value } }
        try Task.checkCancellation()
        return try await work()
    }
}
