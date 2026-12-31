import Foundation

/// A service on the internet that writes down what it hears: what it is sent and what its answers mean. It opens no
/// connection itself.
public protocol SpeechWire: Sendable {
    var engine: TranscriptionEngineID { get }
    /// Whether it hears from the moment it is open, or says when it is ready.
    var hearsOnceOpen: Bool { get }
    /// Whether it says that it has nothing else to say.
    var saysGoodbye: Bool { get }
    /// Never holds the key.
    func address(for session: SpeechWireSession) -> URL
    /// The only place where the key goes.
    func header(key: String) -> (name: String, value: String)
    func message(for samples: [Float]) -> SpeechWireMessage
    /// Asks for the words it still owes.
    var farewell: [SpeechWireMessage] { get }
    /// Empty for what does not matter here.
    func read(_ message: String) -> [SpeechWireEvent]
}

public struct SpeechWireSession: Hashable, Sendable {
    /// The language of the meeting first, then the others the person uses.
    public var languages: [String]
    /// Names and terms to favour.
    public var vocabulary: [String]

    public init(languages: [String], vocabulary: [String] = []) {
        self.languages = languages
        self.vocabulary = vocabulary
    }

    /// Codes such as "pt", without repetition.
    var languageCodes: [String] {
        var seen: Set<String> = []
        return languages.compactMap { identifier in
            guard let code = Locale.Language(identifier: identifier).languageCode?.identifier.lowercased() else { return nil }
            let known = ["nb": "no", "nn": "no", "fil": "tl"][code] ?? code
            return seen.insert(known).inserted ? known : nil
        }
    }

    /// Both services refuse the connection past 500 tokens or 1,000 characters, and say that few terms work better.
    var terms: [String] {
        var characters = 0
        return Array(
            vocabulary.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count >= 2 && $0.count <= 50 }.prefix(50)
                .prefix {
                    characters += $0.count
                    return characters <= 1_000
                }
        )
    }
}

public enum SpeechWireMessage: Hashable, Sendable {
    case data(Data)
    case text(String)
}

/// Times are in seconds of the audio sent over this connection. `nil` where the service does not tell.
public enum SpeechWireEvent: Hashable, Sendable {
    case ready
    /// Everything that is not settled yet. The next one replaces it.
    case open(String, from: TimeInterval?, to: TimeInterval?)
    /// Stays as it is. `heardUntil` is how much audio it answers for, words or not.
    case settled(String, from: TimeInterval?, to: TimeInterval?, heardUntil: TimeInterval?)
    /// It said all it had to say.
    case ended
    case failed(CloudSpeechProblem)
}

/// Why a service on the internet does not transcribe.
public enum CloudSpeechProblem: Error, Hashable, Sendable {
    case noKey
    case refusedKey
    case noCredit
    /// Its terms have to be accepted on its page first.
    case termsNotAccepted
    /// Too many meetings at once, or too many people.
    case busy
    /// It did not accept how it was asked, which trying again does not change.
    case rejected
    case unreachable

    /// Trying again would end the same way.
    public var isLasting: Bool {
        switch self {
        case .noKey, .refusedKey, .noCredit, .termsNotAccepted, .rejected: true
        case .busy, .unreachable: false
        }
    }

    /// From the answer to the request that opens the connection.
    public init(status: Int?) {
        self = switch status {
        case 401?, 403?: .refusedKey
        case 402?: .noCredit
        case 429?: .busy
        case let status? where (400..<500).contains(status): .rejected
        default: .unreachable
        }
    }

    /// For the settings, where the key was just pasted.
    public func message(for engine: TranscriptionEngineID) -> String {
        let name = engine.serviceName ?? ""
        return switch self {
        case .noKey: L("Falta a chave da \(name).", "The \(name) key is missing.")
        case .refusedKey: L("A \(name) não aceitou esta chave.", "\(name) did not accept this key.")
        case .noCredit: L("A conta da \(name) está sem crédito.", "The \(name) account is out of credit.")
        case .termsNotAccepted:
            L("Aceite os termos da transcrição no site da \(name).", "Accept the transcription terms on the \(name) website.")
        case .busy: L("A \(name) está ocupada. Tente de novo daqui a pouco.", "\(name) is busy. Try again in a moment.")
        case .rejected: L("A \(name) recusou o pedido.", "\(name) turned the request down.")
        case .unreachable: L("Não foi possível falar com a \(name). Confira a conexão.", "\(name) could not be reached. Check the connection.")
        }
    }

    /// For a meeting that goes on with this Mac.
    public func handover(from engine: TranscriptionEngineID) -> String {
        let name = engine.serviceName ?? ""
        return switch self {
        case .unreachable, .busy, .rejected:
            L("A \(name) não respondeu. Este Mac assumiu a transcrição.", "\(name) did not answer. This Mac took over the transcript.")
        case .noKey, .refusedKey, .noCredit, .termsNotAccepted:
            message(for: engine) + " " + L("Este Mac assumiu a transcrição.", "This Mac took over the transcript.")
        }
    }
}

extension TranscriptionEngineID {
    /// What the service calls itself. `nil` for what runs on this Mac.
    public var serviceName: String? {
        switch self {
        case .apple, .multilingual: nil
        case .deepgram: "Deepgram"
        case .elevenLabs: "ElevenLabs"
        }
    }

    /// How to talk to it. `nil` for what runs on this Mac.
    public var wire: (any SpeechWire)? {
        switch self {
        case .apple, .multilingual: nil
        case .deepgram: DeepgramWire()
        case .elevenLabs: ElevenLabsWire()
        }
    }
}

enum SpeechWireFormat {
    /// 16-bit little-endian PCM.
    static func pcm(_ samples: [Float]) -> Data {
        var data = Data(capacity: samples.count * 2)
        for sample in samples {
            let value = Int16(max(-1, min(1, sample.isFinite ? sample : 0)) * 32_767)
            data.append(UInt8(truncatingIfNeeded: value))
            data.append(UInt8(truncatingIfNeeded: value >> 8))
        }
        return data
    }

    static func address(_ base: String, _ query: [(String, String)]) -> URL {
        var components = URLComponents(string: base) ?? URLComponents()
        components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // A plus sign means a space there, and `URLComponents` leaves it alone.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
        return components.url ?? URL(filePath: "/")
    }

    static func object(_ message: String) -> JSONValue? { try? JSONValue(parsing: message) }
}
