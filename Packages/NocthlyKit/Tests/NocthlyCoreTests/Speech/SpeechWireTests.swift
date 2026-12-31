import Foundation
import NocthlyCore
import Testing

struct SpeechWireTests {
    private func query(_ url: URL) -> [String: [String]] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(grouping: items, by: \.name).mapValues { $0.compactMap(\.value) }
    }

    private let session = SpeechWireSession(
        languages: ["pt-BR", "en-US", "pt-PT"], vocabulary: ["Ana Prado", "C++", "x", " Órbita & Cia ", String(repeating: "a", count: 51)]
    )

    @Test func deepgramIsAskedNotToKeepAnything() {
        let url = DeepgramWire().address(for: session), query = query(url)
        #expect(url.scheme == "wss" && url.host() == "api.deepgram.com" && url.path() == "/v1/listen")
        #expect(query["mip_opt_out"] == ["true"])
        #expect(query["redact_usage"] == ["true"])
        #expect(query["model"] == ["nova-3"])
        #expect(query["language"] == ["multi"])
        #expect(query["language_hint"] == ["pt", "en"])
        #expect(query["keyterm"] == ["Ana Prado", "C++", "Órbita & Cia"])
        #expect(url.absoluteString.contains("C%2B%2B"))
        #expect(url.absoluteString.contains("Ana%20Prado"))
    }

    @Test func deepgramGetsNoLanguageItWouldRefuse() {
        let only = query(DeepgramWire().address(for: SpeechWireSession(languages: ["ur-PK", "en"])))
        #expect(only["language"] == ["ur"])
        #expect(only["language_hint"] == nil)
        let some = query(DeepgramWire().address(for: SpeechWireSession(languages: ["nb-NO", "ur"])))
        #expect(some["language"] == ["multi"])
        #expect(some["language_hint"] == ["no"])
    }

    @Test func elevenLabsHearsTheLanguagesOfThePerson() {
        let url = ElevenLabsWire().address(for: session), query = query(url)
        #expect(url.host() == "api.elevenlabs.io" && url.path() == "/v1/speech-to-text/realtime")
        #expect(query["model_id"] == ["scribe_v3_live"])
        #expect(query["language_code"] == ["pt"])
        #expect(query["secondary_languages"] == ["en"])
        #expect(query["keyterms"]?.count == 3)
    }

    @Test(arguments: [TranscriptionEngineID.deepgram, .elevenLabs])
    func theKeyGoesOnlyInTheHeader(_ engine: TranscriptionEngineID) throws {
        let wire = try #require(engine.wire)
        #expect(!wire.address(for: session).absoluteString.contains("secret"))
        #expect(wire.header(key: "secret").value.hasSuffix("secret"))
        #expect(engine.secretKey == "transcription.\(engine.rawValue)")
        #expect(wire.engine == engine)
    }

    @Test func termsStayWithinWhatTheServicesTake() {
        let many = SpeechWireSession(languages: ["en"], vocabulary: (0..<200).map { "Termo muito comprido número \($0)" })
        let terms = query(ElevenLabsWire().address(for: many))["keyterms"] ?? []
        #expect(!terms.isEmpty && terms.count <= 50)
        #expect(terms.reduce(0) { $0 + $1.count } <= 1_000)
    }

    @Test func soundIsSentAsSixteenBits() {
        #expect(DeepgramWire().message(for: [0, 1, -1, 2, .nan]) == .data(Data([0, 0, 0xFF, 0x7F, 0x01, 0x80, 0xFF, 0x7F, 0, 0])))
        #expect(ElevenLabsWire().message(for: [0, 1]) == .text(
            #"{"message_type":"input_audio_chunk","audio_base_64":"AAD/fw==","commit":false,"sample_rate":16000}"#
        ))
        #expect(ElevenLabsWire().farewell == [.text(
            #"{"message_type":"input_audio_chunk","audio_base_64":"","commit":true,"sample_rate":16000}"#
        )])
    }

    @Test func readsDeepgram() {
        let wire = DeepgramWire()
        #expect(wire.read(Recorded.deepgramGuess) == [.open("another big", from: 0.2971154, to: 1.039875)])
        #expect(wire.read(Recorded.deepgramFinal) == [.settled("Another big problem.", from: 0.29, to: 1.6, heardUntil: 2)])
        #expect(wire.read(Recorded.deepgramSilence) == [.settled("", from: 2, to: 4.5, heardUntil: 4.5)])
        #expect(wire.read(Recorded.deepgramGoodbye) == [.ended])
        #expect(wire.read(#"{"type":"SpeechStarted","channel":[0,1],"timestamp":1}"#).isEmpty)
        #expect(wire.read("not json").isEmpty)
    }

    @Test func readsElevenLabs() {
        let wire = ElevenLabsWire()
        #expect(wire.read(Recorded.elevenLabsStart) == [.ready])
        #expect(wire.read(#"{"message_type":"partial_transcript","text":"My phone number is 415","turn_probability":0.08}"#)
            == [.open("My phone number is 415", from: nil, to: nil)])
        // Comes twice, and the times are in the second one.
        #expect(wire.read(#"{"message_type":"committed_transcript","text":"Hello there."}"#).isEmpty)
        #expect(wire.read(Recorded.elevenLabsFinal) == [.settled("Hello there.", from: 0.5, to: 1.25, heardUntil: 1.25)])
        #expect(wire.read(#"{"message_type":"auth_error","error":"Invalid API key"}"#) == [.failed(.refusedKey)])
        #expect(wire.read(#"{"message_type":"quota_exceeded","error":"…"}"#) == [.failed(.noCredit)])
        #expect(wire.read(#"{"message_type":"session_time_limit_exceeded","error":"…"}"#) == [.failed(.unreachable)])
        #expect(wire.read(#"{"message_type":"invalid_request","error":"…"}"#) == [.failed(.rejected)])
        #expect(wire.read(#"{"message_type":"something_new"}"#).isEmpty)
    }

    @Test func theAnswerToTheConnectionSaysWhy() {
        #expect(CloudSpeechProblem(status: 401) == .refusedKey)
        #expect(CloudSpeechProblem(status: 402) == .noCredit)
        #expect(CloudSpeechProblem(status: 429) == .busy)
        #expect(CloudSpeechProblem(status: 400) == .rejected)
        #expect(CloudSpeechProblem(status: 503) == .unreachable)
        #expect(CloudSpeechProblem(status: nil) == .unreachable)
        #expect(CloudSpeechProblem.unreachable.handover(from: .deepgram).contains("Deepgram"))
    }
}

/// Messages as the documentation of each service shows them, with other words.
enum Recorded {
    static let deepgramGuess = """
        {"type":"Results","channel_index":[0,1],"duration":1.039875,"start":0.0,"is_final":false,"speech_final":false,
        "channel":{"alternatives":[{"transcript":"another big","confidence":0.96,"words":[
        {"word":"another","start":0.2971154,"end":0.7971154,"confidence":0.95},
        {"word":"big","start":0.85173076,"end":1.039875,"confidence":0.96}]}]},"metadata":{"request_id":"r","model_uuid":"m",
        "model_info":{"name":"general","version":"v","arch":"nova-3"}}}
        """
    static let deepgramFinal = """
        {"type":"Results","channel_index":[0,1],"duration":2,"start":0,"is_final":true,"speech_final":true,
        "channel":{"alternatives":[{"transcript":"Another big problem.","confidence":0.99,"words":[
        {"word":"another","start":0.29,"end":0.8,"confidence":0.95,"punctuated_word":"Another"},
        {"word":"problem","start":1.1,"end":1.6,"confidence":0.96,"punctuated_word":"problem."}]}]}}
        """
    static let deepgramSilence = """
        {"type":"Results","channel_index":[0,1],"duration":2.5,"start":2,"is_final":true,"speech_final":false,
        "channel":{"alternatives":[{"transcript":"","confidence":0,"words":[]}]}}
        """
    static let deepgramGoodbye = """
        {"type":"Metadata","transaction_key":"deprecated","request_id":"8c8ebea9","sha256":"e3b0","created":"2024-08-29T22:37:55.202Z","duration":0.0,"channels":0}
        """
    static let elevenLabsStart = """
        {"message_type":"session_started","session_id":"s","config":{"sample_rate":16000,"audio_format":"pcm_16000"}}
        """
    static let elevenLabsFinal = """
        {"message_type":"committed_transcript_with_timestamps","text":"Hello there.","language_code":"en","words":[
        {"text":"Hello","start":0.5,"end":0.8,"type":"word","logprob":0},{"text":" ","start":0.8,"end":0.82,"type":"spacing","logprob":0},
        {"text":"there.","start":0.82,"end":1.25,"type":"word","logprob":0}]}
        """
}
