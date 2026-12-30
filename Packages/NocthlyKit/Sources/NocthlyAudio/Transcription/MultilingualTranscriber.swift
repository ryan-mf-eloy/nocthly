import FluidAudio
import Foundation
import NocthlyCore

/// Transcribes meetings that mix languages and says who spoke, with models that run on the device.
struct MultilingualTranscriber: TranscriptionEngine {
    /// Audio per step of the recogniser. Shorter steps answer sooner but lose punctuation.
    private static let step = 1_120
    /// Share of the download that belongs to the recogniser.
    private static let recognizerShare = 0.77

    let vocabulary: [String]
    private let models = MutexBox<SharedNemotronMultilingualModels?>(nil)
    private let speakers = SpeakerTracker()

    init(vocabulary: [String]) { self.vocabulary = vocabulary }

    func prepare(progress: @escaping @Sendable (Double?) -> Void) async throws {
        let folder = MultilingualModel.folder
        let isInstalled = MultilingualModel.isInstalled
        // Loading files already on disk has no measurable progress.
        let report: @Sendable (Double) -> Void = { progress(isInstalled ? nil : $0) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let shared = try await StreamingNemotronMultilingualAsrManager.downloadAndPreloadShared(
                languageCode: "auto", chunkMs: Self.step, to: folder,
                progressHandler: { report($0.fractionCompleted * Self.recognizerShare) }
            )
            models.withLock { $0 = shared }
            try Task.checkCancellation()
            try await speakers.load(from: folder) { report(Self.recognizerShare + $0 * (1 - Self.recognizerShare)) }
            try MultilingualModel.markInstalled()
        } catch {
            try Task.checkCancellation()
            throw TranscriptionFailure.modelUnavailable
        }
    }

    func transcribe(
        _ chunks: AsyncStream<AudioChunk>, from source: AudioSource, emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) async throws {
        guard let shared = models.withLock({ $0 }) else { throw TranscriptionFailure.modelUnavailable }
        let manager = StreamingNemotronMultilingualAsrManager()
        try await manager.loadFromShared(shared)
        await manager.setLanguage("auto")
        // Favouring many terms, or very short ones, makes the model hear them where nobody said them.
        let terms = vocabulary.filter { $0.count >= 3 }.prefix(20).map { CustomVocabularyTerm(text: $0) }
        if !terms.isEmpty { await manager.setCustomVocabulary(terms) }

        var stream = RecognizerStream(
            source: source, recognizer: NemotronRecognizer(manager: manager), speakers: source == .others ? speakers : nil,
            stepLength: Self.step * Int(StreamTimeline.sampleRate) / 1_000, emit: emit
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
