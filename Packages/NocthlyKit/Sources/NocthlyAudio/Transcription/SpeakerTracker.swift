import CoreML
import FluidAudio
import Foundation
import NocthlyCore

/// Tells voices apart while the meeting runs.
///
/// An actor because the diarizer keeps mutable state and is not thread-safe.
actor SpeakerTracker: SpeakerTracking {
    private var diarizer: Nemotron3Diarizer?
    private var timeline: SpeakerTimeline?
    private var heardUntil: TimeInterval = 0

    func load(from folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        // Latency of about three seconds. The faster variants confuse voices more often, and the text itself is not
        // held back: it appears without a name first.
        let config = Nemotron3Config.fast32
        let models = try await Nemotron3Models.loadFromHuggingFace(config: config, cacheDirectory: folder) {
            progress($0.fractionCompleted)
        }
        diarizer = Nemotron3Diarizer(config: config, models: models)
    }

    func add(_ chunk: AudioChunk) throws -> TimeInterval {
        guard let diarizer else { return chunk.end }
        // After a failure the recogniser hears its last seconds again. The diarizer already knows them.
        var chunk = chunk
        let known = Int(((heardUntil - chunk.start) * StreamTimeline.sampleRate).rounded())
        if timeline != nil, known > 0 {
            chunk = AudioChunk(samples: Array(chunk.samples.dropFirst(known)), start: heardUntil)
            guard !chunk.samples.isEmpty else { return timeline?.end ?? 0 }
        }
        if timeline == nil {
            timeline = SpeakerTimeline(origin: chunk.start)
        } else if chunk.start > heardUntil {
            // The recogniser started again after a failure and lost a moment of audio.
            let missing = Int((chunk.start - heardUntil) * StreamTimeline.sampleRate)
            diarizer.appendAudio([Float](repeating: 0, count: missing))
        }
        heardUntil = chunk.end
        diarizer.appendAudio(chunk.samples)
        return append(try diarizer.processBufferedAudio())
    }

    func finish() throws -> TimeInterval {
        guard let diarizer else { return .infinity }
        self.diarizer = nil
        return append(try diarizer.finishStream())
    }

    func split(_ utterance: Utterance) -> [SpeakerTimeline.Part] {
        timeline?.split(utterance) ?? [SpeakerTimeline.Part(speaker: nil, utterance: utterance)]
    }

    func forget(before time: TimeInterval) { timeline?.forget(before: time) }

    private func append(_ results: [Nemotron3ChunkResult]) -> TimeInterval {
        for result in results {
            timeline?.append(probabilities: result.probabilities, speakers: result.numSpeakers)
        }
        return timeline?.end ?? 0
    }
}
