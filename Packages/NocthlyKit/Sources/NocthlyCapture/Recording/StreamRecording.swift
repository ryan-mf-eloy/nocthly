import AVFoundation
import CoreGraphics
import Foundation
import NocthlyCore
import ScreenCaptureKit

/// A ScreenCaptureKit stream that is written to this Mac and goes to its folder once it is whole.
///
/// `@unchecked Sendable`: `SCStream` is not marked as Sendable, but it is created here, never replaced, and its methods may
/// be called from any thread. All state that changes lives in `events` and `writer`.
final class StreamRecording: RecordingEngine, @unchecked Sendable {
    private let stream: SCStream
    private let writer: RecordingWriter
    private let events: RecordingEvents
    private let slot: RecordingShelf.Slot
    private let keeper: RecordingKeeper
    private let settings: AppSettings.Capture
    private let startedAt: Date
    private let activity: any NSObjectProtocol
    /// Keeps what the person chose in the picker of macOS open for this app.
    private let choice: PickedContent?

    init(
        _ target: CaptureTarget, settings: AppSettings.Capture, shelf: RecordingShelf, keeper: RecordingKeeper,
        find: (CaptureTarget) async throws -> CaptureSource
    ) async throws {
        if settings.recordsMicrophone, await !AVAudioApplication.requestRecordPermission() {
            throw CaptureError.microphonePermissionDenied
        }
        // The person hears now, and not at the end, that the folder chosen for captures is not there. The general one has
        // somewhere else to go.
        if settings.folder != nil { _ = try keeper.files.folder(for: settings) }
        let source = try await find(target)
        let plan = try RecordingPlan(
            contentSize: source.contentSize, region: source.region, scale: source.scale, quality: settings.recordingQuality,
            framesPerSecond: settings.framesPerSecond,
            // What macOS itself would record the screen with on this Mac.
            supportsHEVC: SCRecordingOutputConfiguration().availableVideoCodecTypes.contains(.hevc)
        )
        let slot = try shelf.add()
        let events = RecordingEvents(target: target)
        let sounds: [SCStreamOutputType] = (settings.recordsSystemAudio ? [.audio] : []) + (settings.recordsMicrophone ? [.microphone] : [])
        do {
            let writer = try RecordingWriter(plan, sounds: sounds, to: slot.movie) { events.ended.fulfill(.failed($0)) }
            stream = SCStream(filter: source.filter, configuration: source.recordingConfiguration(plan, settings: settings), delegate: events)
            for type in [.screen] + sounds { try stream.addStreamOutput(writer, type: type, sampleHandlerQueue: writer.queue) }
            self.writer = writer
        } catch {
            slot.remove()
            throw CaptureError(screenCapture: error)
        }
        self.events = events
        self.slot = slot
        self.keeper = keeper
        self.settings = settings
        choice = source.choice
        startedAt = Date()
        // Nobody touches the Mac while recording a talk; the display must not turn off.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Screen recording"
        )
    }

    deinit { ProcessInfo.processInfo.endActivity(activity) }

    func start() async throws {
        do {
            try writer.start()
            try await stream.startCapture()
        } catch {
            throw CaptureError(screenCapture: error)
        }
        events.captureStarted.fulfill(())
        // Capture is running at this point. The first frame normally follows at once; if it is late the recording goes on,
        // and `finish` checks what was really written.
        _ = await writer.started.value(within: .seconds(3))
        if let detail = writer.failed.current { throw CaptureError.saveFailed(detail) }
    }

    func interruption() async -> RecordingInterruption.Reason? {
        await events.ended.value() ?? nil
    }

    func finish() async throws -> CaptureItem {
        let end = await stop()
        guard await writer.finish(at: end) else {
            slot.remove()
            throw CaptureError.emptyRecording
        }
        do {
            return try await keeper.keep(slot, startedAt: startedAt, settings: settings)
        } catch {
            // A file nobody can open is told by what stopped it.
            if error as? CaptureError == .unreadableVideo, let detail = writer.failed.current { throw CaptureError.saveFailed(detail) }
            throw error
        }
    }

    func discard() async {
        _ = await writer.finish(at: await stop())
        slot.remove()
    }

    /// - Returns: when it ended, on the clock of the stream.
    private func stop() async -> CMTime {
        events.ended.fulfill(nil)
        let end = (stream.synchronizationClock ?? .hostTimeClock).time
        guard events.captureStarted.current != nil, events.streamStopped.current == nil else { return end }
        // Fails only if the stream stopped by itself in this very moment, which is just as good.
        try? await stream.stopCapture()
        return end
    }
}

/// Receives the callbacks of the stream, on whatever queue ScreenCaptureKit uses.
final class RecordingEvents: NSObject, SCStreamDelegate, Sendable {
    /// The stream runs; set by `StreamRecording`.
    let captureStarted = Promise<Void>()
    /// Why the recording ended; `nil` when this app ended it.
    let ended = Promise<RecordingInterruption.Reason?>()
    let streamStopped = Promise<Void>()
    private let target: CaptureTarget
    /// Runs while nothing of the target is on screen.
    private let absence = MutexBox<Task<Void, Never>?>(nil)

    init(target: CaptureTarget) {
        self.target = target
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        streamStopped.fulfill(())
        ended.fulfill(RecordingInterruption.Reason(screenCapture: error))
    }

    /// Nothing that is being recorded is on screen any more: the display is gone, or the window was closed or just
    /// minimised. The stream itself would go on recording nothing, and does not tell when a minimised window closes.
    func streamDidBecomeInactive(_ stream: SCStream) {
        let watch = Task { [ended, target] in
            var wasMissing = false
            while !Task.isCancelled, ended.current == nil {
                let content = try? await CaptureSource.content(onScreenWindowsOnly: false)
                let isMissing = !(content?.has(target) ?? ScreenCaptureService.exists(target))
                // A display also goes away for a moment while its arrangement changes.
                if isMissing, wasMissing { return ended.fulfill(.sourceClosed) }
                wasMissing = isMissing
                try? await Task.sleep(for: .seconds(2))
            }
        }
        absence.withLock { [watch] current in
            current?.cancel()
            current = watch
        }
    }

    func streamDidBecomeActive(_ stream: SCStream) {
        absence.withLock { current in
            current?.cancel()
            current = nil
        }
    }
}

private extension SCShareableContent {
    func has(_ target: CaptureTarget) -> Bool {
        switch target {
        case .window(let id): windows.contains { $0.windowID == id }
        // A display that is only asleep is still connected, and may not be in the list.
        case .display(let id), .region(let id, _): CGDisplayIsOnline(id) != 0
        }
    }
}
