import Foundation
import NocthlyCore

/// How far the text stays behind a voice whose beginning and end are known. All times are in seconds of the recording.
struct HearingTimes: Sendable {
    let voice: ClosedRange<TimeInterval>
    /// From the first sound to the first text.
    private(set) var first: TimeInterval?
    /// From the last sound to the last text that stays as it is.
    private(set) var settled: TimeInterval?
    private(set) var text = ""
    private var delays: [TimeInterval] = []
    private var reached: TimeInterval = 0

    init(voice: ClosedRange<TimeInterval>) { self.voice = voice }

    /// - Returns: `nil` when nothing but silence is in it.
    init?(_ samples: [Float], sampleRate: Double) {
        guard let first = samples.firstIndex(where: { abs($0) > 0.01 }), let last = samples.lastIndex(where: { abs($0) > 0.01 }) else { return nil }
        self.init(voice: Double(first) / sampleRate...Double(last) / sampleRate)
    }

    /// Between something being said and being read. Half of it takes less.
    var typical: TimeInterval? {
        delays.isEmpty ? nil : delays.sorted()[delays.count / 2]
    }

    mutating func note(_ event: TranscriptEvent, at time: TimeInterval) {
        guard !event.text.allSatisfy(\.isWhitespace) else { return }
        first = first ?? time - voice.lowerBound
        // Silence after the last word delays nothing.
        let end = min(event.end, voice.upperBound)
        if end > reached {
            reached = end
            delays.append(time - end)
        }
        guard event.isFinal else { return }
        settled = time - voice.upperBound
        text += (text.isEmpty ? "" : " ") + event.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
