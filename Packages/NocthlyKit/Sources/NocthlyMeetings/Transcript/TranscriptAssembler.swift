import Foundation
import NocthlyCore

/// Turns recognition events of both sources into one readable transcript.
///
/// Final events are kept as *fragments* while something still being recognised could change their paragraph:
/// echo found late, or more words of the same speaker. After that their paragraph is *settled*: it never changes
/// again and can be stored in a repository that only appends.
struct TranscriptAssembler: Sendable {
    struct Tuning: Hashable, Sendable {
        /// Longest pause inside a paragraph.
        var joinGap: TimeInterval = 2.5
        /// A paragraph this long ends at the next full stop…
        var comfortableLength = 260
        /// …and never grows beyond this.
        var maximumLength = 520
        var maximumDuration: TimeInterval = 60
        /// The microphone hears the speakers: same words, less than this apart.
        var echoWindow: TimeInterval = 2
        var echoSimilarity = 0.8
        /// How long a source may take to report speech it is not showing yet.
        var settleDelay: TimeInterval = 6
        /// Volatile text older than this no longer holds paragraphs back.
        var staleVolatile: TimeInterval = 60
        init() {}
    }

    private let tuning: Tuning
    /// Paragraphs that no longer change, in the order they settled.
    private(set) var settled: [TranscriptSegment]
    private var fragments: [TranscriptSegment] = []
    private var pending: [AudioSource: TranscriptEvent] = [:]
    private var latest: TimeInterval = 0

    /// Everything said so far, in order.
    private(set) var segments: [TranscriptSegment]
    /// Paragraphs that may still change.
    private(set) var open: [TranscriptSegment] = []
    /// Text still being recognised.
    private(set) var volatile: [AudioSource: String] = [:]
    /// The paragraph each of those texts will be part of, when it is not a new one.
    private(set) var continued: [AudioSource: UUID] = [:]

    init(tuning: Tuning = Tuning(), settled: [TranscriptSegment] = []) {
        self.tuning = tuning
        self.settled = settled
        segments = settled.sorted(by: Self.isBefore)
        latest = settled.map(\.end).max() ?? 0
    }

    mutating func apply(_ event: TranscriptEvent) {
        var event = event
        event.text = SpeechText.tidy(event.text)
        event.start = event.start.isFinite ? max(0, event.start) : latest
        event.end = event.end.isFinite ? max(event.start, event.end) : event.start
        latest = max(latest, event.end)

        if event.isFinal {
            pending[event.source] = nil
            add(event)
            settle()
            refreshSegments()
        } else {
            pending[event.source] = event.text.isEmpty ? nil : event
        }
        refreshVolatile()
    }

    /// Keeps the words that were still being recognised and settles everything.
    mutating func finish() {
        for source in AudioSource.allCases {
            if let event = pending.removeValue(forKey: source) { add(event) }
        }
        settled += open(from: fragments)
        fragments = []
        refreshSegments()
        refreshVolatile()
    }

    /// Everything said in the last seconds before `time`, including what comes after it.
    func recent(_ seconds: TimeInterval, before time: TimeInterval) -> [TranscriptSegment] {
        segments.filter { $0.end >= time - seconds }
    }

    // MARK: Fragments

    private mutating func add(_ event: TranscriptEvent) {
        guard !event.text.isEmpty else { return }
        if event.source == .me, isEcho(event.text, start: event.start, end: event.end) { return }
        let fragment = TranscriptSegment(
            source: event.source, speaker: event.speaker, text: event.text, start: event.start, end: event.end
        )
        let index = fragments.firstIndex { Self.isBefore(fragment, $0) } ?? fragments.endIndex
        fragments.insert(fragment, at: index)
        if event.source == .others {
            fragments = fragments.filter { $0.source == .others || !isEcho($0.text, start: $0.start, end: $0.end) }
        }
    }

    private static func isBefore(_ first: TranscriptSegment, _ second: TranscriptSegment) -> Bool {
        (first.start, first.end) < (second.start, second.end)
    }

    private func open(from fragments: [TranscriptSegment]) -> [TranscriptSegment] {
        var paragraphs: [TranscriptSegment] = []
        for fragment in fragments {
            if let last = paragraphs.last, continues(last, with: fragment) {
                paragraphs[paragraphs.count - 1].text = Self.join(last.text, fragment.text)
                paragraphs[paragraphs.count - 1].end = max(last.end, fragment.end)
            } else {
                paragraphs.append(fragment)
            }
        }
        return paragraphs
    }

    private func continues(_ paragraph: TranscriptSegment, with next: TranscriptSegment) -> Bool {
        guard paragraph.source == next.source, paragraph.speaker == next.speaker,
              next.start - paragraph.end <= tuning.joinGap,
              max(paragraph.end, next.end) - paragraph.start <= tuning.maximumDuration,
              paragraph.text.count + next.text.count < tuning.maximumLength
        else { return false }
        let endsSentence = paragraph.text.last.map { ".?!…".contains($0) } ?? false
        return !(endsSentence && paragraph.text.count >= tuning.comfortableLength)
    }

    private static func join(_ first: String, _ second: String) -> String {
        if let mark = second.first, ".,;:?!…)".contains(mark) { return first + second }
        return first + " " + second
    }

    /// Only a prefix settles: taking a paragraph from the middle would let its neighbours merge.
    private mutating func settle() {
        let unsettledFrom = AudioSource.allCases.map { source in
            if let event = pending[source], latest - event.start < tuning.staleVolatile { return event.start }
            return latest - tuning.settleDelay
        }.min() ?? latest
        let horizon = unsettledFrom - max(tuning.joinGap, tuning.echoWindow)
        let ready = open(from: fragments).prefix { $0.end < horizon }
        guard !ready.isEmpty else { return }
        settled += ready
        let next = open(from: fragments).dropFirst(ready.count).first
        fragments = next.flatMap { next in fragments.firstIndex { $0.id == next.id } }.map { Array(fragments[$0...]) } ?? []
    }

    private mutating func refreshSegments() {
        open = open(from: fragments)
        segments = (settled + open).sorted(by: Self.isBefore)
    }

    private mutating func refreshVolatile() {
        volatile = pending.mapValues(\.text)
        if let event = pending[.me], isEcho(event.text, start: event.start, end: event.end) { volatile[.me] = nil }
        continued = [:]
        for source in volatile.keys {
            guard let event = pending[source] else { continue }
            let next = TranscriptSegment(source: source, speaker: event.speaker, text: event.text, start: event.start, end: event.end)
            if let last = open.last(where: { Self.isBefore($0, next) }), continues(last, with: next) { continued[source] = last.id }
        }
    }

    // MARK: Echo

    /// Whether the microphone only repeated what the meeting app was playing.
    private func isEcho(_ text: String, start: TimeInterval, end: TimeInterval) -> Bool {
        func isNear(_ otherStart: TimeInterval, _ otherEnd: TimeInterval) -> Bool {
            max(start - otherEnd, otherStart - end) < tuning.echoWindow
        }
        var heard = settled.suffix(12).filter { $0.source == .others && isNear($0.start, $0.end) }.map(\.text)
        heard += fragments.filter { $0.source == .others && isNear($0.start, $0.end) }.map(\.text)
        if let event = pending[.others], isNear(event.start, event.end) { heard.append(event.text) }
        guard !heard.isEmpty else { return false }

        let said = SpeechText.normalized(text)
        guard !said.isEmpty else { return true }
        // A short answer such as "sim" is easily part of a longer sentence without being its echo.
        if said.utf8.count < 12 || said.split(separator: " ").count < 3 {
            return heard.contains { SpeechText.similarity(said, SpeechText.normalized($0)) > tuning.echoSimilarity }
        }
        return SpeechText.containment(of: said, in: SpeechText.normalized(heard.joined(separator: " "))) > tuning.echoSimilarity
    }
}
