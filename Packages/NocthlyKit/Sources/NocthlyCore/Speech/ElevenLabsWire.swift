import Foundation

/// ElevenLabs' Scribe v3 Live. https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime
public struct ElevenLabsWire: SpeechWire {
    public init() {}

    public var engine: TranscriptionEngineID { .elevenLabs }
    public var hearsOnceOpen: Bool { false }
    public var saysGoodbye: Bool { false }

    public func address(for session: SpeechWireSession) -> URL {
        var query = [
            ("model_id", "scribe_v3_live"), ("audio_format", "pcm_16000"), ("include_timestamps", "true"),
            // A sentence is settled once it is followed by this much quiet.
            ("commit_strategy", "vad"), ("vad_silence_threshold_secs", "0.8"),
            // Says now and then that it heard nobody, so that quiet is not kept to be heard again.
            ("keepalive_interval_ms", "5000"),
        ]
        let codes = session.languageCodes
        if let main = codes.first { query.append(("language_code", main)) }
        query += codes.dropFirst().prefix(3).map { ("secondary_languages", $0) }
        query += session.terms.map { ("keyterms", $0) }
        return SpeechWireFormat.address("wss://api.elevenlabs.io/v1/speech-to-text/realtime", query)
    }

    public func header(key: String) -> (name: String, value: String) { ("xi-api-key", key) }

    public func message(for samples: [Float]) -> SpeechWireMessage { chunk(SpeechWireFormat.pcm(samples), isLast: false) }

    /// Settles what is open. Nothing tells that it was the last answer.
    public var farewell: [SpeechWireMessage] { [chunk(Data(), isLast: true)] }

    private func chunk(_ audio: Data, isLast: Bool) -> SpeechWireMessage {
        .text(
            #"{"message_type":"input_audio_chunk","audio_base_64":""# + audio.base64EncodedString()
                + #"","commit":\#(isLast),"sample_rate":16000}"#
        )
    }

    public func read(_ message: String) -> [SpeechWireEvent] {
        guard let answer = SpeechWireFormat.object(message), let kind = answer["message_type"]?.stringValue else { return [] }
        let text = answer["text"]?.stringValue ?? ""
        switch kind {
        case "session_started": return [.ready]
        case "partial_transcript": return [.open(text, from: nil, to: nil)]
        // The same words come once more with their times, right after `committed_transcript`.
        case "committed_transcript_with_timestamps":
            let words = (answer["words"]?.arrayValue ?? []).filter { $0["type"]?.stringValue != "spacing" }
            let to = words.last?["end"]?.doubleValue
            return [.settled(text, from: words.first?["start"]?.doubleValue, to: to, heardUntil: to)]
        case "auth_error": return [.failed(.refusedKey)]
        case "quota_exceeded": return [.failed(.noCredit)]
        case "unaccepted_terms": return [.failed(.termsNotAccepted)]
        case "rate_limited", "resource_exhausted", "queue_overflow": return [.failed(.busy)]
        case "input_error", "invalid_request", "chunk_size_exceeded": return [.failed(.rejected)]
        // One that ran out of time, or heard nobody for long, only has to be opened again.
        case "error", "transcriber_error", "commit_throttled", "session_time_limit_exceeded", "insufficient_audio_activity":
            return [.failed(.unreachable)]
        default: return []
        }
    }
}
