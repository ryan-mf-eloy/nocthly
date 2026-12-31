import Foundation

/// Every preference. Unknown keys are ignored and missing keys take the default, so old files keep loading.
public struct AppSettings: Codable, Hashable, Sendable {
    public struct General: Codable, Hashable, Sendable {
        /// `nil` follows the system.
        @Defaulted<NilDefault<AppLanguage>> public var language: AppLanguage?
        @Defaulted<FalseDefault> public var launchAtLogin: Bool
        /// Follow the screen with the pointer instead of the one with the notch.
        @Defaulted<FalseDefault> public var followsPointerScreen: Bool
        /// Off, the panel stays open while the person works in other apps.
        @Defaulted<FalseDefault> public var closesOnOutsideClick: Bool
        /// The panel takes the keyboard whenever it opens. For those who move around the interface with it.
        @Defaulted<FalseDefault> public var opensWithKeyboard: Bool
        @Defaulted<FalseDefault> public var didOnboard: Bool
        /// What the assistant calls the user, and what it listens for in meetings.
        @Defaulted<EmptyDefault<String>> public var userName: String
        @Defaulted<EmptyDefault<[String]>> public var userAliases: [String]
        public init() {}
    }

    public struct Appearance: Codable, Hashable, Sendable {
        public enum Background: String, Codable, CaseIterable, Sendable { case solid, gradient }
        @Defaulted<FirstCaseDefault<Background>> public var background: Background
        /// 0 = barely see-through, 1 = most see-through at the bottom. Gradient only.
        @Defaulted<HalfDefault> public var translucency: Double
        @Defaulted<FalseDefault> public var reducesMotion: Bool
        public init() {}
    }

    public struct Privacy: Codable, Hashable, Sendable {
        @Defaulted<TrueDefault> public var hidesFromCapture: Bool
        /// Closes the panel by itself when a call starts.
        @Defaulted<TrueDefault> public var collapsesWhenCallStarts: Bool
        public init() {}
    }

    public struct AI: Codable, Hashable, Sendable {
        /// Model per purpose. Missing purposes use the assistant's model.
        @Defaulted<EmptyDictionaryDefault<ModelPurpose, ModelRef>> public var models: [ModelPurpose: ModelRef]
        /// How much each model thinks. One level per model, because their scales do not compare. A model that is
        /// missing here uses its service's default.
        @Defaulted<EmptyDictionaryDefault<ModelRef, ReasoningEffort>> public var efforts: [ModelRef: ReasoningEffort]
        /// Extra instructions appended to every prompt.
        @Defaulted<EmptyDefault<String>> public var instructions: String
        /// Names of the app's own tools the user chose to always allow. The tools of a connection are in its `policies`.
        @Defaulted<EmptyDefault<[String]>> public var alwaysAllowedTools: [String]
        public init() {}
    }

    public struct Meetings: Codable, Hashable, Sendable {
        @Defaulted<TrueDefault> public var detectsMeetings: Bool
        @Defaulted<NilDefault<String>> public var locale: String?
        @Defaulted<FirstCaseDefault<TranscriptionEngineID>> public var engine: TranscriptionEngineID
        @Defaulted<TrueDefault> public var answersWhenCalled: Bool
        @Defaulted<TrueDefault> public var liveInsights: Bool
        /// Images of what the others share, taken by themselves while the meeting is on screen.
        @Defaulted<TrueDefault> public var capturesSharedScreen: Bool
        @Defaulted<FalseDefault> public var keepsAudio: Bool
        @Defaulted<TrueDefault> public var createsNote: Bool
        /// Days that a finished meeting stays in the app. 0 keeps them forever. The notes made from it and what is in the
        /// person's folder stay.
        @Defaulted<ZeroDefault> public var keepsDays: Int
        public init() {}
    }

    /// The general folder for what is also kept as files. See `folder(for:)`.
    public struct Storage: Codable, Hashable, Sendable {
        /// `nil` is the usual one. It can be inside a cloud drive.
        @Defaulted<NilDefault<URL>> public var folder: URL?
        /// The images of each meeting, with its notes and its transcript.
        @Defaulted<TrueDefault> public var keepsMeetings: Bool
        @Defaulted<FalseDefault> public var keepsNotes: Bool
        public init() {}
    }

    public struct Notes: Codable, Hashable, Sendable {
        /// A folder of their own for the notes as Markdown files, e.g. inside an Obsidian vault.
        @Defaulted<NilDefault<URL>> public var mirrorFolder: URL?
        @Defaulted<FifteenDefault> public var fontSize: Double
        public init() {}
    }

    public struct Capture: Codable, Hashable, Sendable {
        public enum ImageFormat: String, Codable, CaseIterable, Sendable { case png, jpeg, heic }
        public enum Quality: String, Codable, CaseIterable, Sendable { case high, balanced, small }
        /// A folder of their own for the captures.
        @Defaulted<NilDefault<URL>> public var folder: URL?
        @Defaulted<FirstCaseDefault<ImageFormat>> public var imageFormat: ImageFormat
        /// Off, a notice shows the capture with a button to edit it.
        @Defaulted<FalseDefault> public var opensEditor: Bool
        @Defaulted<TrueDefault> public var copiesToClipboard: Bool
        @Defaulted<FalseDefault> public var showsCursorInScreenshots: Bool
        @Defaulted<FirstCaseDefault<Quality>> public var recordingQuality: Quality
        @Defaulted<SixtyDefault> public var framesPerSecond: Int
        @Defaulted<TrueDefault> public var recordsSystemAudio: Bool
        @Defaulted<FalseDefault> public var recordsMicrophone: Bool
        @Defaulted<TrueDefault> public var showsCursorInRecordings: Bool
        public init() {}
    }

    /// The history of what is copied. Off until the person asks for it, because macOS may ask about it.
    public struct Clipboard: Codable, Hashable, Sendable {
        @Defaulted<FalseDefault> public var isEnabled: Bool
        /// 0 keeps them forever.
        @Defaulted<ThirtyDefault> public var keepsDays: Int
        /// Also leaves out what only looks like a password, a key or a card.
        @Defaulted<TrueDefault> public var refusesSecrets: Bool
        /// Bundle identifiers of apps the person never wants copied from. Password managers are always left out.
        @Defaulted<EmptyDefault<[String]>> public var excludedApps: [String]
        /// Nothing is kept until then, `.distantFuture` being until the person says so. It is here for a pause to last when
        /// the app opens again. Set it through `ClipboardService`.
        @Defaulted<NilDefault<Date>> public var pausedUntil: Date?
        public init() {}
    }

    public struct Player: Codable, Hashable, Sendable {
        @Defaulted<TrueDefault> public var isEnabled: Bool
        /// The cover and the bars beside the closed notch.
        @Defaulted<TrueDefault> public var showsWhenClosed: Bool
        /// The name of each new song, for a moment.
        @Defaulted<TrueDefault> public var announcesTracks: Bool
        /// Asks only the players that Apple or their makers document how to ask. Browsers and other apps are then not seen.
        @Defaulted<FalseDefault> public var usesOnlyOfficialWays: Bool
        public init() {}
    }

    public struct Projects: Codable, Hashable, Sendable {
        /// The one in use, on every screen. `nil` is everything. Read it through `ProjectDesk`.
        @Defaulted<NilDefault<UUID>> public var current: UUID?
        public init() {}
    }

    @Defaulted<InitDefault<General>> public var general: General
    @Defaulted<InitDefault<Appearance>> public var appearance: Appearance
    @Defaulted<InitDefault<Privacy>> public var privacy: Privacy
    @Defaulted<InitDefault<AI>> public var ai: AI
    @Defaulted<InitDefault<Meetings>> public var meetings: Meetings
    @Defaulted<InitDefault<Storage>> public var storage: Storage
    @Defaulted<InitDefault<Notes>> public var notes: Notes
    @Defaulted<InitDefault<Capture>> public var capture: Capture
    @Defaulted<InitDefault<Clipboard>> public var clipboard: Clipboard
    @Defaulted<InitDefault<Player>> public var player: Player
    @Defaulted<InitDefault<Projects>> public var projects: Projects

    public init() {}

    /// Whether something happens when a call starts.
    public var noticesCalls: Bool { meetings.detectsMeetings || privacy.collapsesWhenCallStarts }

    /// The model for a purpose, falling back to the assistant's.
    public func model(for purpose: ModelPurpose) -> ModelRef? {
        ai.models[purpose] ?? ai.models[.assistant]
    }
}
