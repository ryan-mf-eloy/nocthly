import Foundation
import NocthlyCore

/// Cuts a long recording where nobody speaks, so that a recogniser gets it bit by bit and no word is lost in between.
struct SpeechPieces: Sendable {
    static let length: TimeInterval = 300
    /// The quietest moment of this last part of a piece is where it ends.
    static let search: TimeInterval = 20
    static let pause: TimeInterval = 0.3

    private var samples: [Float] = []
    private var start: TimeInterval = 0

    private var end: TimeInterval { start + Double(samples.count) / StreamTimeline.sampleRate }

    /// - Returns: what is ready to be heard.
    mutating func add(_ new: [Float], at time: TimeInterval) -> [AudioChunk] {
        guard !new.isEmpty else { return [] }
        var ready: [AudioChunk] = []
        // Parts without sound are left out of the file. The words after one keep their own time.
        if time.isFinite, abs(time - end) > 0.25 {
            ready += finish()
            start = max(0, time)
        }
        samples += new
        while samples.count >= Self.count(Self.length) {
            let cut = quietest()
            ready.append(AudioChunk(samples: Array(samples[..<cut]), start: start))
            start += Double(cut) / StreamTimeline.sampleRate
            samples.removeFirst(cut)
        }
        return ready
    }

    mutating func finish() -> [AudioChunk] {
        guard !samples.isEmpty else { return [] }
        defer {
            start = end
            samples = []
        }
        return [AudioChunk(samples: samples, start: start)]
    }

    private func quietest() -> Int {
        let end = Self.count(Self.length), pause = Self.count(Self.pause)
        let moments = stride(from: end - Self.count(Self.search), through: end - pause, by: pause / 2)
        let moment = moments.min { Loudness.rms(samples[$0..<$0 + pause]) < Loudness.rms(samples[$1..<$1 + pause]) }
        return (moment ?? end - pause) + pause / 2
    }

    private static func count(_ time: TimeInterval) -> Int { Int(time * StreamTimeline.sampleRate) }
}
