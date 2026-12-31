import Foundation
import NocthlyCore
import Testing
@testable import NocthlyCapture

/// A recording that only pretends.
private final class FakeRecording: RecordingEngine {
    let ended = Promise<RecordingInterruption.Reason?>()
    let gate = Promise<Void>()
    let finishGate = Promise<Void>()
    let discarded = MutexBox(false)
    let finishes = MutexBox(0)
    private let startError: CaptureError?
    private let finishError: CaptureError?
    let item = CaptureItem(kind: .recording, fileURL: URL(filePath: "/tmp/a.mp4"), pixelWidth: 10, pixelHeight: 10, duration: 1)

    init(isBlocked: Bool = false, startError: CaptureError? = nil, finishError: CaptureError? = nil) {
        self.startError = startError
        self.finishError = finishError
        if !isBlocked {
            gate.fulfill(())
            finishGate.fulfill(())
        }
    }

    func start() async throws {
        _ = await gate.value()
        if let startError { throw startError }
    }

    func interruption() async -> RecordingInterruption.Reason? { await ended.value() ?? nil }

    func finish() async throws -> CaptureItem {
        finishes.withLock { $0 += 1 }
        ended.fulfill(nil)
        _ = await finishGate.value()
        if let finishError { throw finishError }
        return item
    }

    func discard() async {
        discarded.withLock { $0 = true }
        ended.fulfill(nil)
    }
}

struct RecordingCoordinatorTests {
    private let target = CaptureTarget.display(id: 1)

    private func coordinator(_ engine: FakeRecording) -> RecordingCoordinator {
        RecordingCoordinator { _, _ in engine }
    }

    private func isRecording(_ state: RecordingState?) -> Bool {
        if case .recording? = state { true } else { false }
    }

    @Test func recordsOneAtATime() async throws {
        let engine = FakeRecording()
        let coordinator = coordinator(engine)
        await #expect(throws: CaptureError.notRecording) { try await coordinator.stop() }
        var states = coordinator.stateStream().makeAsyncIterator()
        #expect(await states.next() == .idle)

        try await coordinator.start(target, settings: AppSettings.Capture())
        #expect(isRecording(await states.next()))
        await #expect(throws: CaptureError.alreadyRecording) {
            try await coordinator.start(target, settings: AppSettings.Capture())
        }
        #expect(try await coordinator.stop() == engine.item)
        #expect(await states.next() == .idle)
        await #expect(throws: CaptureError.notRecording) { try await coordinator.stop() }
    }

    @Test func aFailedStartFreesTheRecorder() async throws {
        let coordinator = coordinator(FakeRecording(startError: .screenPermissionDenied))
        await #expect(throws: CaptureError.screenPermissionDenied) {
            try await coordinator.start(target, settings: AppSettings.Capture())
        }
        await #expect(throws: CaptureError.screenPermissionDenied) {
            try await coordinator.start(target, settings: AppSettings.Capture())
        }
        await #expect(throws: CaptureError.notRecording) { try await coordinator.stop() }
    }

    @Test func stoppingWhileItStartsWaitsForIt() async throws {
        let engine = FakeRecording(isBlocked: true)
        engine.finishGate.fulfill(())
        let coordinator = coordinator(engine)
        async let started: Void = coordinator.start(target, settings: AppSettings.Capture())
        while true {
            // Until `start` has reached the actor, there is nothing to stop.
            do {
                async let stopped = coordinator.stop()
                engine.gate.fulfill(())
                #expect(try await stopped == engine.item)
                break
            } catch CaptureError.notRecording {
                await Task.yield()
            }
        }
        try await started
        #expect(engine.finishes.withLock { $0 } == 1)
    }

    @Test func cancellingTheStartDiscardsTheFile() async throws {
        let engine = FakeRecording(isBlocked: true)
        let coordinator = coordinator(engine)
        let start = Task { try await coordinator.start(target, settings: AppSettings.Capture()) }
        start.cancel()
        engine.gate.fulfill(())
        await #expect(throws: CancellationError.self) { try await start.value }
        #expect(engine.discarded.withLock { $0 })
        await #expect(throws: CaptureError.notRecording) { try await coordinator.stop() }
    }

    @Test func twoStopsGetTheSameRecording() async throws {
        let engine = FakeRecording(isBlocked: true)
        engine.gate.fulfill(())
        let coordinator = coordinator(engine)
        try await coordinator.start(target, settings: AppSettings.Capture())
        async let first = coordinator.stop()
        async let second = coordinator.stop()
        engine.finishGate.fulfill(())
        // Whoever comes second either shares the result or finds nothing left to stop.
        let results = [try? await first, try? await second].compactMap(\.self)
        #expect(!results.isEmpty)
        #expect(results.allSatisfy { $0 == engine.item })
        #expect(engine.finishes.withLock { $0 } == 1)
    }

    @Test func anInterruptionKeepsWhatWasRecorded() async throws {
        let engine = FakeRecording()
        let coordinator = coordinator(engine)
        var interruptions = coordinator.interruptionStream().makeAsyncIterator()
        try await coordinator.start(target, settings: AppSettings.Capture())
        engine.ended.fulfill(.sourceClosed)
        let interruption = try #require(await interruptions.next())
        #expect(interruption == RecordingInterruption(reason: .sourceClosed, item: engine.item))
        var states = coordinator.stateStream().makeAsyncIterator()
        #expect(await states.next() == .idle)
        // A stop that was already on its way still gets the recording, once.
        #expect(try await coordinator.stop() == engine.item)
        await #expect(throws: CaptureError.notRecording) { try await coordinator.stop() }
    }

    @Test func anInterruptionWithoutAFileSaysSo() async throws {
        let engine = FakeRecording(finishError: .emptyRecording)
        let coordinator = coordinator(engine)
        var interruptions = coordinator.interruptionStream().makeAsyncIterator()
        try await coordinator.start(target, settings: AppSettings.Capture())
        engine.ended.fulfill(.permissionRevoked)
        #expect(await interruptions.next() == RecordingInterruption(reason: .permissionRevoked, item: nil))
        await #expect(throws: CaptureError.emptyRecording) { try await coordinator.stop() }
        // The recorder is free again.
        try await coordinator.start(target, settings: AppSettings.Capture())
    }
}

struct PromiseTests {
    @Test func everyoneGetsTheFirstValue() async {
        let promise = Promise<Int>()
        async let early = promise.value()
        promise.fulfill(1)
        promise.fulfill(2)
        #expect(await early == 1)
        #expect(await promise.value() == 1)
        #expect(promise.current == 1)
    }

    @Test func waitingHasALimit() async {
        let promise = Promise<Int>()
        #expect(await promise.value(within: .milliseconds(10)) == nil)
        promise.fulfill(3)
        #expect(await promise.value(within: .milliseconds(10)) == 3)
    }

    @Test func cancellationEndsTheWait() async {
        let promise = Promise<Int>()
        let waiting = Task { await promise.value() }
        waiting.cancel()
        #expect(await waiting.value == nil)
    }
}
