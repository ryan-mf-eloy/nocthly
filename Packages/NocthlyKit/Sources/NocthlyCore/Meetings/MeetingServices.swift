import Foundation

public struct DetectedMeeting: Hashable, Sendable {
    /// "us.zoom.xos", "com.google.Chrome", …
    public var bundleID: String
    public var appName: String
    public var title: String?
    public init(bundleID: String, appName: String, title: String? = nil) {
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
    }
}

public protocol MeetingDetecting: Sendable {
    /// Emits the running call, or `nil` when it ends. Costs nothing while nobody listens.
    func meetings() -> AsyncStream<DetectedMeeting?>
}

/// Times count from the moment the transcriber reported `.listening`.
public struct TranscriptEvent: Hashable, Sendable {
    public var source: AudioSource
    public var speaker: String?
    public var text: String
    public var start: TimeInterval
    public var end: TimeInterval
    /// Volatile events are replaced by the next event of the same source.
    public var isFinal: Bool

    public init(source: AudioSource, speaker: String? = nil, text: String, start: TimeInterval, end: TimeInterval, isFinal: Bool) {
        self.source = source
        self.speaker = speaker
        self.text = text
        self.start = start
        self.end = end
        self.isFinal = isFinal
    }
}

public struct TranscriptionRequest: Hashable, Sendable {
    /// Bundle id of the app to listen to; `nil` listens to all system audio.
    public var appBundleID: String?
    public var locale: String
    /// Names and terms to favour, where the engine supports it.
    public var vocabulary: [String]
    public var engine: TranscriptionEngineID
    /// Where to keep the audio. `nil` discards it.
    public var audioFolder: URL?

    public init(
        appBundleID: String?, locale: String, vocabulary: [String] = [],
        engine: TranscriptionEngineID = .apple, audioFolder: URL? = nil
    ) {
        self.appBundleID = appBundleID
        self.locale = locale
        self.vocabulary = vocabulary
        self.engine = engine
        self.audioFolder = audioFolder
    }
}

public enum TranscriptionEngineID: String, Codable, CaseIterable, Sendable {
    case apple
    /// FluidAudio's multilingual model; downloads on first use.
    case multilingual
    /// Services on the internet, with the person's own key. The sound of the meeting goes to them.
    case deepgram, elevenLabs

    /// It has to be told which one is spoken. The services on the internet take it for the main one, and understand the others.
    public var asksLanguage: Bool { self != .multilingual }

    public var sendsAudio: Bool {
        switch self {
        case .apple, .multilingual: false
        case .deepgram, .elevenLabs: true
        }
    }

    /// Where its key is in the `SecretStore`.
    public var secretKey: String? { sendsAudio ? "transcription.\(rawValue)" : nil }
}

public enum TranscriptionUpdate: Hashable, Sendable {
    case preparing(progress: Double?)
    case listening
    case transcript(TranscriptEvent)
    /// 0…1 loudness for the compact waveform, at most 15 per second.
    case level(AudioSource, Float)
    /// Replaces the previous warning. `nil` when nothing is wrong any more.
    case warning(MeetingWarning?)
}

/// Something the person should know while the meeting goes on.
public struct MeetingWarning: Hashable, Sendable {
    public var message: String
    /// The permission that fixes it, for a button that opens its settings.
    public var permission: PermissionKind?

    public init(_ message: String, permission: PermissionKind? = nil) {
        self.message = message
        self.permission = permission
    }
}

public protocol MeetingTranscribing: Sendable {
    /// Captures both sources until the consuming task is cancelled.
    func transcribe(_ request: TranscriptionRequest) -> AsyncThrowingStream<TranscriptionUpdate, any Error>
    /// Loads what the meeting will need, so that its first words come at once. Hears nothing, downloads nothing and
    /// talks to nobody. Lasts until the task is cancelled, and a moment longer: the meeting may be about to begin.
    func warmUp(_ request: TranscriptionRequest) async
    /// Goes on in another language, for both sources, without losing what was said: the old one hears until the new one is
    /// ready, and what it had not understood is heard again. Nothing happens when nobody is transcribing.
    /// - Parameter progress: of the download, when there is one.
    /// - Throws: when the new one cannot be used. The old one goes on.
    func setLanguage(_ locale: String, progress: @escaping @Sendable (Double?) -> Void) async throws
}

extension MeetingTranscribing {
    public func warmUp(_ request: TranscriptionRequest) async {}
}

/// Tells whether a key works, for the settings.
public protocol TranscriptionKeyTesting: Sendable {
    /// Opens a connection and closes it again, without any sound. Throws a `CloudSpeechProblem`.
    func test(_ key: String, for engine: TranscriptionEngineID) async throws
}
