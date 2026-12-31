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

    /// An analyzer that already did what it can before it hears anything.
    private struct Listener {
        var model: Model
        var analyzer: SpeechAnalyzer
        var format: AVAudioFormat
    }

    /// The documented maximum of contextual strings.
    private static let vocabularyLimit = 100
    /// `finalize` returns when the results are published, which is a moment before they are read here.
    private static let resultsDelay = Duration.milliseconds(300)

    let locale: String
    /// How many are transcribed at once.
    private let sources: Int
    /// Somebody reads along, so a first guess is worth having. A recording gets the best words instead.
    private let isLive: Bool
    private let preparation = SharedWork()
    private let ready = MutexBox<[Listener]>([])

    init(locale: String, sources: Int = AudioSource.allCases.count, isLive: Bool = true) {
        self.locale = locale
        self.sources = sources
        self.isLive = isLive
    }

    var isInstalled: Bool {
        get async {
            guard let (model, _) = try? await resolve() else { return false }
            return await AssetInventory.status(forModules: [model.module]) == .installed
        }
    }

    func install(progress: @escaping @Sendable (Double?) -> Void) async throws {
        let (model, locale) = try await resolve()
        do {
            try await Self.install(model, for: locale, progress: progress)
        } catch {
            try Task.checkCancellation()
            throw TranscriptionFailure.modelUnavailable
        }
    }

    func prepare() async throws {
        try await preparation { [sources, ready] in
            for _ in 0..<sources {
                let listener = try await makeListener()
                ready.withLock { $0.append(listener) }
            }
        }
    }

    func release() async {
        let unused = ready.withLock { ready in
            defer { ready = [] }
            return ready
        }
        for listener in unused { await listener.analyzer.cancelAndFinishNow() }
    }

    func transcribe(
        _ chunks: AsyncStream<AudioChunk>, from source: AudioSource, favouring vocabulary: [String],
        heard: @escaping @Sendable (TimeInterval) -> Void, emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) async throws {
        let listener = if let prepared = ready.withLock({ $0.popLast() }) { prepared } else { try await makeListener() }
        let analyzer = listener.analyzer
        if case .dictation = listener.model, !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = Array(vocabulary.prefix(Self.vocabularyLimit))
            try await analyzer.setContext(context)
        }

        // Results count from the first sample the analyzer gets; this is where that sample is in the meeting.
        let origin = MutexBox<TimeInterval>(0)
        let results = MutexBox(AppleResultMapper(source: source))
        let say: @Sendable ((inout AppleResultMapper) -> [TranscriptEvent]) -> Void = { work in
            results.withLock { for event in work(&$0) { emit(.transcript(event)) } }
        }
        let (inputs, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let (pauses, pause) = AsyncStream.makeStream(of: CMTime.self, bufferingPolicy: .bufferingNewest(1))
        try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    try await Self.report(listener.model, origin: origin, heard: heard, say: say)
                }
                group.addTask {
                    defer {
                        continuation.finish()
                        pause.finish()
                    }
                    try await Self.feed(chunks, in: listener.format, origin: origin, to: continuation) { if isLive { pause.yield($0) } }
                }
                group.addTask {
                    // Asking for the final text in a pause brings it seconds earlier than waiting for the analyzer to
                    // decide, and leaves the words before it alone.
                    for await time in pauses {
                        guard (try? await analyzer.finalize(through: time)) != nil else { continue }
                        try await Task.sleep(for: Self.resultsDelay)
                        let start = origin.withLock { $0 }
                        say { $0.settle(until: time.seconds, origin: start) }
                        heard(start + time.seconds)
                    }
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

    // MARK: - Model

    private func resolve() async throws -> (Model, Locale) {
        let wanted = Locale(identifier: locale)
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) {
            // The options of Apple's preset for live transcription. Without `fastResults` the first guess waits for
            // several seconds of audio.
            let transcriber = SpeechTranscriber(
                locale: locale, transcriptionOptions: [], reportingOptions: isLive ? [.volatileResults, .fastResults] : [],
                attributeOptions: []
            )
            return (.speech(transcriber), locale)
        }
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: wanted) else {
            throw TranscriptionFailure.unsupportedLanguage(self.locale)
        }
        let transcriber = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
            reportingOptions: isLive ? [.volatileResults, .frequentFinalization] : [], attributeOptions: []
        )
        return (.dictation(transcriber), locale)
    }

    private func makeListener() async throws -> Listener {
        let (model, _) = try await resolve()
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [model.module]) else {
            throw TranscriptionFailure.modelUnavailable
        }
        // Stays in memory for a while, so that the next conversation starts at once.
        let analyzer = SpeechAnalyzer(modules: [model.module], options: .init(priority: .userInitiated, modelRetention: .lingering))
        try await analyzer.prepareToAnalyze(in: format)
        return Listener(model: model, analyzer: analyzer, format: format)
    }

    private static func install(
        _ model: Model, for locale: Locale, progress: @escaping @Sendable (Double?) -> Void
    ) async throws {
        await makeRoom(for: locale)
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [model.module]) else { return }
        let observation = Task {
            while !Task.isCancelled {
                progress(request.progress.fractionCompleted)
                try await Task.sleep(for: .milliseconds(250))
            }
        }
        defer { observation.cancel() }
        try await request.downloadAndInstall()
    }

    /// The one before, which a meeting still listens with while another gets ready.
    private static let latest = MutexBox<String?>(nil)

    /// An app may only keep a few languages installed; the one to use now is worth more than an earlier one.
    private static func makeRoom(for locale: Locale) async {
        let before = latest.withLock { latest in
            defer { latest = locale.identifier(.bcp47) }
            return latest
        }
        let reserved = await AssetInventory.reservedLocales
        guard !reserved.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }),
              reserved.count >= AssetInventory.maximumReservedLocales, 
              let oldest = reserved.first(where: { $0.identifier(.bcp47) != before }) ?? reserved.first
        else { return }
        await AssetInventory.release(reservedLocale: oldest)
    }

    // MARK: - Audio and results

    /// - Parameter onPause: called with the time of a pause after somebody spoke, as the analyzer counts it.
    private static func feed(
        _ chunks: AsyncStream<AudioChunk>, in format: AVAudioFormat, origin: MutexBox<TimeInterval>,
        to inputs: AsyncStream<AnalyzerInput>.Continuation, onPause: (CMTime) -> Void
    ) async throws {
        guard let converter = SampleConverter(from: StreamTimeline.sampleRate, to: format) else {
            throw TranscriptionFailure.modelUnavailable
        }
        var isFirst = true
        var pauses = SpeechPauses()
        var frames: Int64 = 0
        for await chunk in chunks {
            if isFirst {
                isFirst = false
                origin.withLock { $0 = chunk.start }
            }
            guard let buffer = converter.buffer(chunk.samples), buffer.frameLength > 0 else { continue }
            frames += Int64(buffer.frameLength)
            inputs.yield(AnalyzerInput(buffer: buffer))
            if pauses.hear(chunk) { onPause(CMTime(value: frames, timescale: CMTimeScale(format.sampleRate))) }
        }
    }

    private static func report(
        _ model: Model, origin: MutexBox<TimeInterval>, heard: @Sendable (TimeInterval) -> Void,
        say: @Sendable ((inout AppleResultMapper) -> [TranscriptEvent]) -> Void
    ) async throws {
        func take(_ result: some SpeechModuleResult, _ text: AttributedString) {
            let start = origin.withLock { $0 }, settledUntil = result.resultsFinalizationTime.seconds
            say {
                $0.events(
                    text: String(text.characters), start: result.range.start.seconds, end: result.range.end.seconds,
                    isFinal: result.isFinal, settledUntil: settledUntil, origin: start
                )
            }
            if settledUntil.isFinite { heard(start + settledUntil) }
        }
        switch model {
        case .speech(let transcriber):
            for try await result in transcriber.results { take(result, result.text) }
        case .dictation(let transcriber):
            for try await result in transcriber.results { take(result, result.text) }
        }
        // What was right from the start does not always come again as a final result.
        let start = origin.withLock { $0 }
        say { $0.settleAll(origin: start) }
    }
}
