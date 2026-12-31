import FluidAudio
import Foundation
import NocthlyCore

/// Transcribes meetings that mix languages and says who spoke, with models that run on the device.
struct MultilingualTranscriber: TranscriptionEngine {
    /// Audio per step of the recogniser: the shortest one it was exported for. The words are the same as with longer
    /// steps; punctuation gets scarcer in long sessions, which is why `RecognizerStream` starts them afresh.
    static let step = 560
    /// Share of the download that belongs to the recogniser.
    private static let recognizerShare = 0.77

    private let preparation = SharedWork()
    private let models = MutexBox<SharedNemotronMultilingualModels?>(nil)
    private let speakers = SpeakerTracker()

    var isInstalled: Bool { MultilingualModel.isInstalled }

    func install(progress: @escaping @Sendable (Double?) -> Void) async throws {
        if !isInstalled { try await load(progress: progress) }
    }

    func prepare() async throws {
        if models.withLock({ $0 }) == nil { try await load { _ in } }
    }

    /// Downloads what is not on disk yet and loads all of it.
    private func load(progress: @escaping @Sendable (Double) -> Void) async throws {
        try await preparation { [models, speakers] in
            let folder = MultilingualModel.folder
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let variant = try await StreamingNemotronMultilingualAsrManager.downloadVariant(
                    languageCode: "auto", chunkMs: Self.step, to: folder,
                    progressHandler: { progress($0.fractionCompleted * Self.recognizerShare) }
                )
                let shared = try await StreamingNemotronMultilingualAsrManager.preloadShared(from: variant)
                models.withLock { $0 = shared }
                try Task.checkCancellation()
                try await speakers.load(from: folder) { progress(Self.recognizerShare + $0 * (1 - Self.recognizerShare)) }
                try MultilingualModel.markInstalled(recognizer: variant)
            } catch {
                try Task.checkCancellation()
                throw TranscriptionFailure.modelUnavailable
            }
        }
    }

    func transcribe(
        _ chunks: AsyncStream<AudioChunk>, from source: AudioSource, favouring vocabulary: [String],
        heard: @escaping @Sendable (TimeInterval) -> Void, emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) async throws {
        try await prepare()
        guard let shared = models.withLock({ $0 }) else { throw TranscriptionFailure.modelUnavailable }
        let manager = StreamingNemotronMultilingualAsrManager()
        try await manager.loadFromShared(shared)
        await manager.setLanguage("auto")
        // Favouring many terms, or very short ones, makes the model hear them where nobody said them.
        let terms = vocabulary.filter { $0.count >= 3 }.prefix(20).map { CustomVocabularyTerm(text: $0) }
        if !terms.isEmpty { await manager.setCustomVocabulary(terms) }

        var stream = RecognizerStream(
            source: source, recognizer: NemotronRecognizer(manager: manager), speakers: source == .others ? speakers : nil,
            stepLength: Self.step * Int(StreamTimeline.sampleRate) / 1_000, heard: heard, emit: emit
        )
        for await chunk in chunks { try await stream.add(chunk) }
        try Task.checkCancellation()
        try await stream.finish()
        await manager.cleanup()
    }
}

private struct NemotronRecognizer: StreamingRecognizer {
    let manager: StreamingNemotronMultilingualAsrManager

    func recognize(_ samples: [Float]) async throws -> [RecognizedToken] {
        _ = try await manager.process(samples: samples)
        return Self.tokens(await manager.getTokenTimings())
    }

    func finish() async throws -> [RecognizedToken] {
        Self.tokens(try await manager.finishWithTokenTimings().timings)
    }

    func reset() async { await manager.reset() }

    private static func tokens(_ timings: [TokenTiming]) -> [RecognizedToken] {
        timings.map { RecognizedToken(text: $0.token, start: $0.startTime, end: $0.endTime) }
    }
}
