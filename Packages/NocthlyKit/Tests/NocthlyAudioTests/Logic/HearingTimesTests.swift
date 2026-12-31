import NocthlyCore
import Testing
@testable import NocthlyAudio

@Suite("How far the text is behind the voice")
struct HearingTimesTests {
    private func event(_ text: String, until end: Double, isFinal: Bool = false) -> TranscriptEvent {
        TranscriptEvent(source: .others, text: text, start: 0, end: end, isFinal: isFinal)
    }

    @Test func countsFromTheVoiceAndNotFromTheRecording() {
        var times = HearingTimes(voice: 1...5)
        times.note(event(" ", until: 1), at: 1.1)
        times.note(event("Good", until: 1.5), at: 2)
        times.note(event("Good morning", until: 2), at: 2.75)
        // Said again, which brings nothing new to read.
        times.note(event("Good morning", until: 2), at: 4)
        times.note(event("Good morning everyone.", until: 6, isFinal: true), at: 6)
        #expect(times.first == 1)
        #expect(times.typical == 0.75)
        #expect(times.settled == 1)
        #expect(times.text == "Good morning everyone.")
    }

    @Test func findsTheVoiceInARecording() {
        let samples = [Float](repeating: 0, count: 100) + [Float](repeating: 0.2, count: 101) + [Float](repeating: 0.001, count: 50)
        #expect(HearingTimes(samples, sampleRate: 100)?.voice == 1...2)
        #expect(HearingTimes([Float](repeating: 0, count: 100), sampleRate: 100) == nil)
    }
}
