import AVFoundation
import Foundation
import NocthlyCore

/// Writes down what is said in an audio or video file, on this Mac and faster than the recording plays.
public struct FileTranscriber: SpeechReading {
    private let settings: @Sendable () -> AppSettings

    /// - Parameter settings: the language and the engine are the ones of meetings.
    public init(settings: @escaping @Sendable () -> AppSettings) { self.settings = settings }

    public func listen(to recording: URL, upTo limit: TimeInterval, onLine: @escaping @Sendable (SpokenLine) -> Void) async throws {
        let sound = try await RecordedSound(recording, upTo: limit)
        let engine = self.engine
        try await engine.prepare { _ in }
        var pieces = SpeechPieces()
        while let (samples, time) = try sound.next() {
            try Task.checkCancellation()
            for piece in pieces.add(samples, at: time) { try await Self.transcribe(piece, with: engine, onLine) }
        }
        for piece in pieces.finish() { try await Self.transcribe(piece, with: engine, onLine) }
    }

    /// The multilingual engine only when it is already here: a file is no moment for a big download. The engines of the
    /// cloud are for meetings, and a file stays on this Mac.
    private var engine: any TranscriptionEngine {
        let meetings = settings().meetings
        if meetings.engine == .multilingual, MultilingualModel.isInstalled { return MultilingualTranscriber(vocabulary: []) }
        let language = AppLanguage.current.rawValue
        let spoken = Locale.preferredLanguages.first { $0.lowercased().hasPrefix(language.prefix(2)) } ?? language
        return AppleTranscriber(locale: meetings.locale ?? spoken, vocabulary: [])
    }

    private static func transcribe(
        _ piece: AudioChunk, with engine: any TranscriptionEngine, _ onLine: @escaping @Sendable (SpokenLine) -> Void
    ) async throws {
        let (chunks, continuation) = AsyncStream.makeStream(of: AudioChunk.self)
        // In the size a meeting brings them.
        let length = Int(StreamTimeline.sampleRate)
        for first in stride(from: 0, to: piece.samples.count, by: length) {
            let samples = Array(piece.samples[first..<min(first + length, piece.samples.count)])
            continuation.yield(AudioChunk(samples: samples, start: piece.start + Double(first) / StreamTimeline.sampleRate))
        }
        continuation.finish()
        // As the person's own voice: finding out who speaks would only delay it.
        try await engine.transcribe(chunks, from: .me) { update in
            guard case .transcript(let event) = update, event.isFinal, !event.text.isEmpty else { return }
            onLine(SpokenLine(start: event.start, text: event.text))
        }
    }
}

/// The sound of a file as the recognisers want it.
private final class RecordedSound {
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput

    init(_ url: URL, upTo limit: TimeInterval) async throws {
        // A movie can say that its sound is in another file or on a server. Those stay closed.
        let asset = AVURLAsset(url: url, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw FileReadingError.empty }
        reader = try AVAssetReader(asset: asset)
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: StreamTimeline.sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: limit, preferredTimescale: 600))
        guard reader.canAdd(output) else { throw FileReadingError.damaged }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? FileReadingError.damaged }
    }

    deinit { reader.cancelReading() }

    /// - Returns: `nil` at the end.
    func next() throws -> (samples: [Float], time: TimeInterval)? {
        while let sample = output.copyNextSampleBuffer() {
            guard let block = sample.dataBuffer else { continue }
            let count = CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.stride
            guard count > 0 else { continue }
            var samples = [Float](repeating: 0, count: count)
            let status = samples.withUnsafeMutableBytes { bytes in
                bytes.baseAddress.map { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count, destination: $0) }
            }
            guard status == kCMBlockBufferNoErr else { throw FileReadingError.damaged }
            return (samples, sample.presentationTimeStamp.seconds)
        }
        guard reader.status == .completed else { throw reader.error ?? FileReadingError.damaged }
        return nil
    }
}
