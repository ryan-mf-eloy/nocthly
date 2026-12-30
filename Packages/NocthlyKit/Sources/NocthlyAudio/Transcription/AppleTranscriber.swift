import AVFAudio
import CoreMedia
import Foundation
import NocthlyCore
import Speech

/// Transcribes on the device with the Speech framework, one analyzer per source.
struct AppleTranscriber: TranscriptionEngine {
    private enum Model {
        case speech(SpeechTranscriber)
        /// Knows more languages, with less accuracy in long conversations.
        case dictation(DictationTranscriber)

        var module: any SpeechModule {
            switch self {
            case .speech(let transcriber): transcriber
            case .dictation(let transcriber): transcriber
            }
        }
    }

    /// The documented maximum of contextual strings.
    private static let vocabularyLimit = 100

    let locale: String
    let vocabulary: [String]

    func prepare(progress: @escaping @Sendable (Double?) -> Void) async throws {
        let (model, locale) = try await resolve()
        let isInstalled = await AssetInventory.status(forModules: [model.module]) == .installed
        await Self.makeRoom(for: locale)
        do {
            // Asked for installed models too: the request reserves the language, so that macOS does not remove it.
            guard let request = try await AssetInventory.assetInstallationRequest(supporting: [model.module]) else { return }
            let observation = Task {
                while !Task.isCancelled {
                    progress(request.progress.fractionCompleted)
                    try await Task.sleep(for: .milliseconds(250))
                }
            }
            defer { observation.cancel() }
            try await request.downloadAndInstall()
        } catch {
            try Task.checkCancellation()
            guard isInstalled else { throw TranscriptionFailure.modelUnavailable }
        }
    }

    func transcribe(
        _ chunks: AsyncStream<AudioChunk>, from source: AudioSource, emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) async throws {
        let (model, _) = try await resolve()
        let analyzer = SpeechAnalyzer(modules: [model.module])
        if case .dictation = model, !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = Array(vocabulary.prefix(Self.vocabularyLimit))
            try await analyzer.setContext(context)
        }

        // Results count from the first sample the analyzer gets; this is where that sample is in the meeting.
        let origin = MutexBox<TimeInterval>(0)
        let (inputs, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    try await Self.report(model, from: source, origin: origin, emit: emit)
                }
                group.addTask {
                    defer { continuation.finish() }
                    try await Self.feed(chunks, for: model, origin: origin, to: continuation)
                }
                group.addTask {
                    // Without a last sample there was no audio at all, and nothing to finalize.
                    if let last = try await analyzer.analyzeSequence(inputs) {
                        try Task.checkCancellation()
                        try await analyzer.finalizeAndFinish(through: last)
                    } else {
                        await analyzer.cancelAndFinishNow()
                    }
                }
                do {
                    try await group.waitForAll()
                } catch {
                    // Ends the results too; the group waits for them.
                    await analyzer.cancelAndFinishNow()
                    throw error
                }
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    private func resolve() async throws -> (Model, Locale) {
        let wanted = Locale(identifier: locale)
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) {
            let transcriber = SpeechTranscriber(
                locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: []
            )
            return (.speech(transcriber), locale)
        }
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: wanted) else {
            throw TranscriptionFailure.unsupportedLanguage(self.locale)
        }
        let transcriber = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
            reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: []
        )
        return (.dictation(transcriber), locale)
    }

    /// An app may only keep a few languages installed; the one to use now is worth more than an earlier one.
    private static func makeRoom(for locale: Locale) async {
        let reserved = await AssetInventory.reservedLocales
        guard !reserved.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }),
              reserved.count >= AssetInventory.maximumReservedLocales, let oldest = reserved.first
        else { return }
        await AssetInventory.release(reservedLocale: oldest)
    }

    private static func feed(
        _ chunks: AsyncStream<AudioChunk>, for model: Model, origin: MutexBox<TimeInterval>,
        to inputs: AsyncStream<AnalyzerInput>.Continuation
    ) async throws {
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [model.module]),
              let converter = SampleConverter(from: StreamTimeline.sampleRate, to: format)
        else {
            throw TranscriptionFailure.modelUnavailable
        }
        var isFirst = true
        for await chunk in chunks {
            if isFirst {
                isFirst = false
                origin.withLock { $0 = chunk.start }
            }
            guard let buffer = converter.buffer(chunk.samples), buffer.frameLength > 0 else { continue }
            inputs.yield(AnalyzerInput(buffer: buffer))
        }
    }

    private static func report(
        _ model: Model, from source: AudioSource, origin: MutexBox<TimeInterval>,
        emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) async throws {
        var events = AppleResultMapper(source: source)
        switch model {
        case .speech(let transcriber):
            for try await result in transcriber.results {
                let event = events.event(
                    text: String(result.text.characters), start: result.range.start.seconds, end: result.range.end.seconds,
                    isFinal: result.isFinal, origin: origin.withLock { $0 }
                )
                if let event { emit(.transcript(event)) }
            }
        case .dictation(let transcriber):
            for try await result in transcriber.results {
                let event = events.event(
                    text: String(result.text.characters), start: result.range.start.seconds, end: result.range.end.seconds,
                    isFinal: result.isFinal, origin: origin.withLock { $0 }
                )
                if let event { emit(.transcript(event)) }
            }
        }
    }
}
