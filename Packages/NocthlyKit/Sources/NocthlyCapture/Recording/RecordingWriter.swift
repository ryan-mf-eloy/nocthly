import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

/// Writes what a stream sends to a movie that can be opened up to its last fragment, even if the app is gone before the
/// end. `SCRecordingOutput` promises nothing about a recording that is not finished; `AVAssetWriter` does.
///
/// `@unchecked Sendable`: after `init` everything is touched only on `queue`, where the stream delivers too.
final class RecordingWriter: NSObject, SCStreamOutput, @unchecked Sendable {
    /// Fragments exist for QuickTime movies. The finished video becomes an MP4 afterwards.
    static let fileType = AVFileType.mov
    /// What a crash may cost.
    static let fragment = CMTime(value: 5, timescale: 1)

    let queue = DispatchQueue(label: "app.nocthly.recording", qos: .userInitiated)
    /// The first frame is written.
    let started = Promise<Void>()
    /// Why the file takes nothing more, for example because the disk is full.
    let failed = Promise<String>()

    private let writer: AVAssetWriter
    private let picture: AVAssetWriterInput
    private let sounds: [SCStreamOutputType: AVAssetWriterInput]
    private var pace = FramePace()
    private var lastFrame: CMSampleBuffer?
    private var isOver = false
    private let onFailure: @Sendable (String) -> Void

    /// - Parameters:
    ///   - sounds: `.audio`, `.microphone`, both or none. Each becomes a track.
    ///   - onFailure: called once, with the same as `failed`.
    init(_ plan: RecordingPlan, sounds: [SCStreamOutputType], to url: URL, onFailure: @escaping @Sendable (String) -> Void = { _ in }) throws {
        self.onFailure = onFailure
        writer = try AVAssetWriter(outputURL: url, fileType: Self.fileType)
        writer.movieFragmentInterval = Self.fragment
        writer.initialMovieFragmentInterval = CMTime(value: 1, timescale: 1)
        // The encoder chooses the bit rate from the size and the frames per second.
        picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: plan.codec == .hevc ? AVVideoCodecType.hevc : .h264,
            AVVideoWidthKey: plan.size.width, AVVideoHeightKey: plan.size.height,
            AVVideoCompressionPropertiesKey: [AVVideoExpectedSourceFrameRateKey: plan.framesPerSecond],
        ])
        let audio: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000,
        ]
        self.sounds = Dictionary(uniqueKeysWithValues: sounds.map { ($0, AVAssetWriterInput(mediaType: .audio, outputSettings: audio)) })
        super.init()
        for input in [picture] + self.sounds.values {
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw CaptureError.saveFailed(url.lastPathComponent) }
            writer.add(input)
        }
    }

    /// Creates the file. Before the stream starts.
    func start() throws {
        try queue.sync {
            guard writer.startWriting() else { throw CaptureError.saveFailed((writer.error ?? CocoaError(.fileWriteUnknown)).localizedDescription) }
        }
    }

    // MARK: Samples, on `queue`

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sample.isValid else { return }
        guard type == .screen else { return sound(sample, type) }
        if Self.isNewFrame(sample) { frame(sample) } else { fill(until: sample.presentationTimeStamp) }
    }

    /// The others only say that nothing changed, or that there is nothing to show.
    private static func isNewFrame(_ sample: CMSampleBuffer) -> Bool {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        guard let status = attachments?.first?[.status] as? Int else { return false }
        return SCFrameStatus(rawValue: status) == .complete && sample.imageBuffer != nil
    }

    func frame(_ sample: CMSampleBuffer) {
        guard isWriting() else { return }
        let isFirst = lastFrame == nil, time = sample.presentationTimeStamp
        if isFirst { writer.startSession(atSourceTime: time) }
        // Also when there is no room for it now: it is what the screen shows from here on.
        lastFrame = sample
        guard picture.isReadyForMoreMediaData, pace.takes(time) else { return }
        append(sample, to: picture)
        if isFirst { started.fulfill(()) }
    }

    func sound(_ sample: CMSampleBuffer, _ type: SCStreamOutputType) {
        // The recording begins with the first frame.
        guard lastFrame != nil, isWriting(), let input = sounds[type] else { return }
        fill(until: sample.presentationTimeStamp)
        if input.isReadyForMoreMediaData { append(sample, to: input) }
    }

    private func fill(until now: CMTime) {
        guard isWriting(), let lastFrame, picture.isReadyForMoreMediaData, let time = pace.repeats(at: now) else { return }
        repeatFrame(lastFrame, at: time)
    }

    private func repeatFrame(_ frame: CMSampleBuffer, at time: CMTime) {
        let timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        if let copy = try? CMSampleBuffer(copying: frame, withNewTiming: [timing]) { append(copy, to: picture) }
    }

    private func append(_ sample: CMSampleBuffer, to input: AVAssetWriterInput) {
        if !input.append(sample) { _ = isWriting() }
    }

    /// Also tells of a failure. The file is written after `append` returned, so a full disk may show only at the next sample.
    private func isWriting() -> Bool {
        guard !isOver else { return false }
        if writer.status == .failed { fail() }
        return writer.status == .writing
    }

    private func fail() {
        guard failed.current == nil else { return }
        let reason = (writer.error ?? CocoaError(.fileWriteUnknown)).localizedDescription
        failed.fulfill(reason)
        onFailure(reason)
    }

    // MARK: End

    /// Closes the file. What was written before a failure stays in it.
    /// - Parameter end: on the clock of the stream. The last frame stands until then.
    /// - Returns: whether there is a video at all.
    func finish(at end: CMTime) async -> Bool {
        let result = Promise<Bool>()
        queue.async { [self] in
            guard !isOver else { return result.fulfill(false) }
            let canGoOn = isWriting()
            isOver = true
            guard let lastFrame else {
                writer.cancelWriting()
                return result.fulfill(false)
            }
            guard canGoOn else { return result.fulfill(true) }
            if picture.isReadyForMoreMediaData, pace.takes(end) {
                repeatFrame(lastFrame, at: end)
                writer.endSession(atSourceTime: end)
            }
            writer.finishWriting { result.fulfill(true) }
        }
        // Closing a file takes a moment, never a minute. If it does, what is on the disk is good up to the last fragment.
        return await result.value(within: .seconds(60)) ?? true
    }
}
