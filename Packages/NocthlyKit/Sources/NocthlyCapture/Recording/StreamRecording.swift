import AVFoundation
import CoreGraphics
import Foundation
import NocthlyCore
import ScreenCaptureKit

/// A ScreenCaptureKit stream that writes straight to a video file.
///
/// `@unchecked Sendable`: `SCStream` and `SCRecordingOutput` are not marked as Sendable, but they are created here,
/// never replaced, and their methods may be called from any thread. All state that changes lives in `events`.
final class StreamRecording: RecordingEngine, @unchecked Sendable {
    private let stream: SCStream
    private let output: SCRecordingOutput
    private let events: RecordingEvents
    private let fileURL: URL
    private let startedAt: Date
    private let activity: any NSObjectProtocol

    init(_ target: CaptureTarget, settings: AppSettings.Capture, files: CaptureFiles) async throws {
        if settings.recordsMicrophone, await !AVCaptureDevice.requestAccess(for: .audio) {
            throw CaptureError.microphonePermissionDenied
        }
        let now = Date()
        let folder = try files.folder(for: settings)
        let source = try await CaptureSource(target)

        let configuration = SCRecordingOutputConfiguration()
        let plan = try RecordingPlan(
            contentSize: source.contentSize, region: source.region, scale: source.scale, quality: settings.recordingQuality,
            framesPerSecond: settings.framesPerSecond,
            supportsHEVC: configuration.availableVideoCodecTypes.contains(.hevc)
        )
        let isMP4 = configuration.availableOutputFileTypes.contains(.mp4)
        let fileURL = CaptureFiles.unusedURL(
            named: CaptureFiles.baseName(for: .recording, at: now), extension: isMP4 ? "mp4" : "mov", in: folder
        )
        configuration.outputURL = fileURL
        configuration.outputFileType = isMP4 ? .mp4 : .mov
        configuration.videoCodecType = plan.codec == .hevc ? .hevc : .h264

        let windowID: UInt32? = if case .window(let id) = target { id } else { nil }
        let events = RecordingEvents(windowID: windowID)
        self.events = events
        startedAt = now
        self.fileURL = fileURL
        output = SCRecordingOutput(configuration: configuration, delegate: events)
        stream = SCStream(filter: source.filter, configuration: source.recordingConfiguration(plan, settings: settings), delegate: events)
        // Nobody touches the Mac while recording a talk; the display must not turn off.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Screen recording"
        )
    }

    deinit { ProcessInfo.processInfo.endActivity(activity) }

    func start() async throws {
        do {
            try stream.addRecordingOutput(output)
            try await stream.startCapture()
        } catch {
            throw CaptureError(screenCapture: error)
        }
        events.captureStarted.fulfill(())
        // Capture is running at this point. The file normally follows within a frame or two; if that report is late
        // the recording goes on, and `finish` checks what was really written.
        _ = await events.started.value(within: .seconds(3))
        if case .failure(let error)? = events.fileCompleted.current { throw error }
    }

    func interruption() async -> RecordingInterruption.Reason? {
        await events.ended.value() ?? nil
    }

    func finish() async throws -> CaptureItem {
        await stop()
        // The file is complete only after this report, which takes longer for long recordings.
        // After a failure it may never come, and what matters is what reached the disk.
        let limit: Duration = events.streamStopped.current == nil ? .seconds(60) : .seconds(10)
        let completion = await events.fileCompleted.value(within: limit)
        await AudioTracks.mixDown(fileURL)
        do {
            let video = try await VideoFile(url: fileURL)
            return CaptureItem(
                kind: .recording, fileURL: fileURL, createdAt: startedAt,
                pixelWidth: video.size.width, pixelHeight: video.size.height, duration: video.duration
            )
        } catch {
            // A container without frames is only a few hundred bytes. Anything larger stays, it may be repairable.
            let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            if size < 4096 { try? FileManager.default.removeItem(at: fileURL) }
            if case .failure(let failure)? = completion { throw failure }
            throw size < 4096 ? CaptureError.emptyRecording : error
        }
    }

    func discard() async {
        await stop()
        if events.captureStarted.current != nil { _ = await events.fileCompleted.value(within: .seconds(5)) }
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func stop() async {
        events.ended.fulfill(nil)
        guard events.captureStarted.current != nil, events.streamStopped.current == nil else { return }
        // Fails only if the stream stopped by itself in this very moment, which is just as good.
        try? await stream.stopCapture()
    }
}

/// Receives the callbacks of the stream and of the file, on whatever queue ScreenCaptureKit uses.
final class RecordingEvents: NSObject, SCStreamDelegate, SCRecordingOutputDelegate, Sendable {
    /// The stream runs; set by `StreamRecording`.
    let captureStarted = Promise<Void>()
    /// The file is being written.
    let started = Promise<Void>()
    /// Success once the file is closed.
    let fileCompleted = Promise<Result<Void, CaptureError>>()
    /// Why the recording ended; `nil` when this app ended it.
    let ended = Promise<RecordingInterruption.Reason?>()
    let streamStopped = Promise<Void>()
    private let windowID: UInt32?

    /// - Parameter windowID: the window being recorded, if it is only one.
    init(windowID: UInt32?) {
        self.windowID = windowID
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        streamStopped.fulfill(())
        ended.fulfill(RecordingInterruption.Reason(screenCapture: error))
    }

    /// Nothing that is being recorded is on screen any more. For a window, that means closed or just minimised;
    /// the stream itself would go on recording nothing.
    func streamDidBecomeInactive(_ stream: SCStream) {
        guard let windowID else { return }
        Task { [ended] in
            guard let content = try? await CaptureSource.content(onScreenWindowsOnly: false),
                  !content.windows.contains(where: { $0.windowID == windowID })
            else { return }
            ended.fulfill(.sourceClosed)
        }
    }

    func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        started.fulfill(())
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        fileCompleted.fulfill(.success(()))
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
        fileCompleted.fulfill(.failure(CaptureError(screenCapture: error)))
        started.fulfill(())
        ended.fulfill(RecordingInterruption.Reason(screenCapture: error))
    }
}
