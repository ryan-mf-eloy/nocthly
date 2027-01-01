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
        /// Two fingers down over the notch open the panel.
        @Defaulted<TrueDefault> public var opensWithPull: Bool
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

    /// How the assistant talks to the person. Their name is in `General` and their own instructions in `AI`.
    public struct Assistant: Codable, Hashable, Sendable {
        public enum Tone: String, Codable, CaseIterable, Sendable { case natural, direct, formal, friendly }
        public enum Length: String, Codable, CaseIterable, Sendable { case balanced, short, detailed }
        public enum Memory: String, Codable, CaseIterable, Sendable { case asks, automatic, off }
        /// What they do, in their words.
        @Defaulted<EmptyDefault<String>> public var role: String
        @Defaulted<FirstCaseDefault<Tone>> public var tone: Tone
        @Defaulted<FirstCaseDefault<Length>> public var length: Length
        /// A BCP 47 code. `nil` answers in the language of the question.
        @Defaulted<NilDefault<String>> public var language: String?
        /// Whatever this says, what comes from outside, such as a meeting or a page, is never kept without asking.
        @Defaulted<FirstCaseDefault<Memory>> public var memory: Memory
        /// Skills that were turned on or off, by `Skill.id`. One that is not here is on when it is the person's own.
        @Defaulted<EmptyDictionaryDefault<String, Bool>> public var skills: [String: Bool]
        public init() {}
    }

    public struct Calendars: Codable, Hashable, Sendable {
        /// `CalendarAccount.Item.id` of those the person does not want to see.
        @Defaulted<EmptyDefault<[String]>> public var hidden: [String]
        /// Addresses of calendars shared with a Google account that are not in its own list, by `CalendarAccount.id`.
        @Defaulted<EmptyDictionaryDefault<String, [String]>> public var added: [String: [String]]
        public init() {}
    }

    public struct Meetings: Codable, Hashable, Sendable {
        @Defaulted<TrueDefault> public var detectsMeetings: Bool
        /// Says it again when a call that was already seen drops and comes back.
        @Defaulted<FalseDefault> public var repeatsNotices: Bool
        /// Bundle identifiers of apps whose calls are not announced.
        @Defaulted<EmptyDefault<[String]>> public var mutedApps: [String]
        /// Minutes before an event of the calendar when the closed notch says that it is coming. See `EventNotices.leads`.
        @Defaulted<TenMinutesDefault> public var minutesBefore: [Int]
        /// What the person speaks to the fields and in files, and in the first meeting. See `spokenLanguage`.
        @Defaulted<NilDefault<String>> public var locale: String?
        /// The one of the last meeting, where it is chosen. See `meetingLanguage`.
        @Defaulted<NilDefault<String>> public var lastLocale: String?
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
        /// How the agenda was last looked at.
        @Defaulted<FirstCaseDefault<AgendaView>> public var agenda: AgendaView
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
        /// Asks the site of a copied link for its title and its picture, when the link is on screen.
        @Defaulted<TrueDefault> public var previewsLinks: Bool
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
    @Defaulted<InitDefault<Assistant>> public var assistant: Assistant
    @Defaulted<InitDefault<Calendars>> public var calendars: Calendars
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
