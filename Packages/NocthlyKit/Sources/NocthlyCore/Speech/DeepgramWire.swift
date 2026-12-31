import Foundation

/// Deepgram's Nova-3. https://developers.deepgram.com/reference/speech-to-text/listen-streaming
public struct DeepgramWire: SpeechWire {
    /// What `language=multi` understands. It refuses the connection for a hint that is not here.
    private static let languages: Set<String> = [
        "af", "ar", "be", "bg", "bn", "bs", "ca", "cs", "da", "de", "el", "en", "es", "et", "fa", "fi", "fr", "gl", "gu", "he",
        "hi", "hr", "hu", "id", "it", "ja", "kn", "ko", "lt", "lv", "mk", "mr", "ms", "nl", "no", "pl", "pt", "ro", "ru", "sk",
        "sl", "sr", "sv", "ta", "te", "th", "tl", "tr", "uk", "vi", "xh", "zh", "zu",
    ]

    public init() {}

    public var engine: TranscriptionEngineID { .deepgram }
    public var hearsOnceOpen: Bool { true }
    public var saysGoodbye: Bool { true }

    public func address(for session: SpeechWireSession) -> URL {
        var query = [
            ("model", "nova-3"), ("encoding", "linear16"), ("sample_rate", "16000"), ("channels", "1"),
            ("interim_results", "true"), ("smart_format", "true"), ("endpointing", "300"),
            // Kept only for as long as it takes to answer, and not used to train.
            ("mip_opt_out", "true"),
            // The names favoured below would otherwise stay in the usage records.
            ("redact_usage", "true"),
        ]
        let codes = session.languageCodes
        if let main = codes.first, !Self.languages.contains(main) {
            query.append(("language", main))
        } else {
            query.append(("language", "multi"))
            query += codes.filter(Self.languages.contains).prefix(4).map { ("language_hint", $0) }
        }
        query += session.terms.map { ("keyterm", $0) }
        return SpeechWireFormat.address("wss://api.deepgram.com/v1/listen", query)
    }

    public func header(key: String) -> (name: String, value: String) { ("Authorization", "Token \(key)") }

    public func message(for samples: [Float]) -> SpeechWireMessage { .data(SpeechWireFormat.pcm(samples)) }

    /// Answers with the last results, a summary and the end of the connection.
    public var farewell: [SpeechWireMessage] { [.text(#"{"type":"CloseStream"}"#)] }

    public func read(_ message: String) -> [SpeechWireEvent] {
        guard let answer = SpeechWireFormat.object(message) else { return [] }
        switch answer["type"]?.stringValue {
        case "Results": return results(answer)
        case "Metadata": return [.ended]
        default: return []
        }
    }

    private func results(_ answer: JSONValue) -> [SpeechWireEvent] {
        guard let start = answer["start"]?.doubleValue, let duration = answer["duration"]?.doubleValue else { return [] }
        let best = answer["channel"]?["alternatives"]?[0]
        let text = best?["transcript"]?.stringValue ?? ""
        let words = best?["words"]?.arrayValue ?? []
        let from = words.first?["start"]?.doubleValue ?? start, to = words.last?["end"]?.doubleValue ?? start + duration
        guard answer["is_final"]?.boolValue == true else { return [.open(text, from: from, to: to)] }
        return [.settled(text, from: from, to: to, heardUntil: start + duration)]
    }
}
