import Foundation

/// In the order they are shown.
public enum SettingsSection: String, CaseIterable, Codable, Hashable, Sendable {
    case general, appearance, ai, assistant, storage, meetings, capture, clipboard, notes, player, privacy
}

/// Screens of the expanded panel.
public enum NotchRoute: Hashable, Sendable {
    case home
    case assistant(conversation: UUID?)
    case meetings(meeting: UUID?)
    case notes(note: UUID?)
    case captures(capture: UUID?)
    case clipboard
    case connections
    case settings(SettingsSection)
    case onboarding
    /// What is playing.
    case player
    /// All the projects, or the page of one.
    case projects(project: UUID?)

    public enum Tab: String, CaseIterable, Hashable, Sendable {
        case home, assistant, meetings, notes, captures, clipboard, connections, settings
    }

    public var tab: Tab? {
        switch self {
        case .home, .player, .projects: .home
        case .assistant: .assistant
        case .meetings: .meetings
        case .notes: .notes
        case .captures: .captures
        case .clipboard: .clipboard
        case .connections: .connections
        case .settings: .settings
        case .onboarding: nil
        }
    }

    public init(tab: Tab) {
        self = switch tab {
        case .home: .home
        case .assistant: .assistant(conversation: nil)
        case .meetings: .meetings(meeting: nil)
        case .notes: .notes(note: nil)
        case .captures: .captures(capture: nil)
        case .clipboard: .clipboard
        case .connections: .connections
        case .settings: .settings(.general)
        }
    }

    /// The list a detail screen goes back to; `nil` at the top level.
    public var parent: NotchRoute? {
        switch self {
        case .assistant(.some): .assistant(conversation: nil)
        case .meetings(.some): .meetings(meeting: nil)
        case .notes(.some): .notes(note: nil)
        case .captures(.some): .captures(capture: nil)
        case .projects(.some): .projects(project: nil)
        case .player, .projects: .home
        default: nil
        }
    }
}

/// Something running in the background, shown beside the closed notch.
public enum LiveActivity: Hashable, Sendable {
    case meeting(id: UUID, startedAt: Date)
    case recording(startedAt: Date)
    case agentWorking(conversation: UUID, label: String)
    /// A question about a meeting is being answered.
    case answering(meeting: UUID)
    /// Music or a video. What it is comes from `AppServices.media`, so that a new song is not a new activity.
    case playing
    /// macOS is asking the person something, or they are in System Settings. The panel is out of the way until then.
    case permission(PermissionKind)
    /// The face wakes up beside the notch and shows the shortcut, for a moment. See `NotchModel.greet()`.
    case greeting

    /// The most important one is shown when several run at once.
    public var priority: Int {
        switch self {
        case .permission: 5
        case .recording: 4
        case .meeting: 3
        case .agentWorking, .answering: 2
        case .playing: 1
        case .greeting: 0
        }
    }
}

/// A short message that drops from the notch and leaves by itself.
public struct Peek: Hashable, Identifiable, Sendable {
    public struct Action: Hashable, Identifiable, Sendable {
        public var id: String
        public var title: String
        /// Shown alone, with the title as its name.
        public var symbol: String?
        public var isPrimary: Bool
        public init(id: String, title: String, symbol: String? = nil, isPrimary: Bool = false) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.isPrimary = isPrimary
        }
    }

    /// A file that speaks for itself, such as the capture that was just taken.
    public struct Picture: Hashable, Sendable {
        public var url: URL
        /// Width over height.
        public var ratio: Double
        /// Of a video.
        public var duration: TimeInterval?
        public init(url: URL, ratio: Double, duration: TimeInterval? = nil) {
            self.url = url
            self.ratio = ratio
            self.duration = duration
        }
    }

    /// An event of the calendar that is about to begin.
    public struct Event: Hashable, Sendable {
        /// Of its calendar, "#RRGGBB".
        public var colorHex: String
        public var joinURL: URL?
        public init(colorHex: String, joinURL: URL? = nil) {
            self.colorHex = colorHex
            self.joinURL = joinURL
        }
    }

    public var id: UUID
    public var symbol: String
    /// Catalog id or `BackendID` whose mark is shown instead of the symbol.
    public var service: String?
    /// Bundle id of an app whose icon is shown instead of the symbol, when there is no mark.
    public var app: String?
    /// Shown large instead of the symbol, with the actions beside it.
    public var picture: Picture?
    /// It is about what is playing. The cover, from `AppServices.media`, is shown instead of the symbol, on one line.
    public var isTrack: Bool
    /// It says that an event is coming, on one short line: the title, and the time left as the message.
    public var event: Event?
    public var title: String
    public var message: String
    /// The message is what matters, such as an answer to say out loud, and the title only says where it comes from.
    public var leadsWithMessage: Bool
    public var actions: [Action]
    /// Opened when the message itself is clicked.
    public var route: NotchRoute?
    /// `nil` stays until answered.
    public var duration: TimeInterval?

    public init(
        id: UUID = UUID(), symbol: String, service: String? = nil, app: String? = nil, picture: Picture? = nil, isTrack: Bool = false,
        event: Event? = nil, title: String, message: String = "", leadsWithMessage: Bool = false, actions: [Action] = [], route: NotchRoute? = nil, duration: TimeInterval? = 6
    ) {
        self.id = id
        self.symbol = symbol
        self.service = service
        self.app = app
        self.picture = picture
        self.isTrack = isTrack
        self.event = event
        self.title = title
        self.message = message
        self.leadsWithMessage = leadsWithMessage
        self.actions = actions
        self.route = route
        self.duration = duration
    }
}

public enum NotchPhase: Hashable, Sendable {
    /// Indistinguishable from the hardware.
    case disguised
    case compact(LiveActivity)
    case peek(Peek)
    case expanded(NotchRoute)

    /// Both are the open panel on the same tab.
    func isSameScreen(as other: NotchPhase) -> Bool {
        guard case .expanded(let route) = self, case .expanded(let another) = other else { return false }
        return route.tab == another.tab
    }
}

/// Where the keys go. An open panel leaves them with the app the person is working in, and only gets them on loan.
public enum NotchKeyboard: Hashable, Sendable {
    /// With the app in front.
    case away
    /// The person clicked where something can be written. Esc gives it back, and the panel stays.
    case lent
    /// The panel opened to be written in, by a shortcut or a command such as "new note". Esc closes it.
    case opened
}

/// Pure transition rules. The window layer sends events and animates to the resulting `phase`.
public struct NotchState: Hashable, Sendable {
    public enum Event: Sendable {
        case toggle
        case open(NotchRoute)
        case close
        /// Closes for good what was open: the next opening starts from home. For the end of the first run.
        case leave
        case escape
        case outsideClick
        /// The keyboard comes, because the person pointed at a place to write.
        case borrowKeyboard
        /// The keyboard goes: what was written is done, or another window took it.
        case returnKeyboard
        /// Opens a screen ready to be written in.
        case write(NotchRoute)
        case show(Peek)
        case dismissPeek(id: UUID)
        case activities([LiveActivity])
        /// Says where the app lives, or stops saying it.
        case greet(Bool)
        /// Shows beside the closed notch which permission is being asked for. `nil` once it is settled.
        case permission(PermissionKind?)
        /// Hides everything, live activities included, until the next explicit opening.
        case panic
    }

    public private(set) var isExpanded = false
    public private(set) var route: NotchRoute = .home
    public private(set) var peeks: [Peek] = []
    public private(set) var activities: [LiveActivity] = []
    public private(set) var isPanicked = false
    public private(set) var isGreeting = false
    public private(set) var permission: PermissionKind?
    public private(set) var keyboard = NotchKeyboard.away
    /// The notice the pointer is over. Nothing takes its place, or a click would land on another one's button.
    public internal(set) var heldNotice: UUID?
    /// Keeps the panel open on outside clicks.
    public var isPinned = false
    /// Off, the panel stays while the person works in other apps.
    public var closesOnOutsideClick = false
    /// Every opening asks for the keyboard, for those who move around the interface with it.
    public var opensWithKeyboard = false

    public init() {}

    public var phase: NotchPhase {
        if isPanicked { return .disguised }
        if isExpanded { return .expanded(route) }
        // Notices wait: the question of macOS is on screen, and one thing at a time is enough.
        if let permission { return .compact(.permission(permission)) }
        if let notice { return .peek(notice) }
        if let activity = activities.max(by: { $0.priority < $1.priority }) { return .compact(activity) }
        return isGreeting ? .compact(.greeting) : .disguised
    }

    /// The notice in front, below the closed notch or inside the open panel. One that leaves by itself goes before
    /// those that wait for an answer: behind them it would never be seen. The first run is not interrupted.
    public var notice: Peek? {
        if isPanicked || (isExpanded && route == .onboarding) || (!isExpanded && permission != nil) { return nil }
        return peeks.first { $0.id == heldNotice } ?? peeks.first { $0.duration != nil } ?? peeks.first
    }

    public mutating func handle(_ event: Event) {
        switch event {
        case .toggle:
            if isExpanded, !isPanicked { close() } else { open(route) }
        case .open(let route):
            open(route)
        case .close:
            close()
        case .leave:
            close()
            route = .home
        case .escape:
            // Onboarding has its own way out, and Esc there would strand a first-time user.
            guard isExpanded, route != .onboarding else { return }
            if keyboard == .lent, !opensWithKeyboard {
                keyboard = .away
            } else if keyboard == .opened, !opensWithKeyboard {
                close()
            } else if let parent = route.parent { route = parent } else { close() }
        case .outsideClick:
            if isExpanded, closesOnOutsideClick, !isPinned, route != .onboarding { close() } else { keyboard = .away }
        case .borrowKeyboard:
            if isExpanded, keyboard == .away { keyboard = .lent }
        case .returnKeyboard:
            keyboard = .away
        case .write(let route):
            let wasOpen = isExpanded
            open(route)
            keyboard = wasOpen ? .lent : .opened
        case .show(let peek):
            peeks.removeAll { $0.id == peek.id }
            // While everything is hidden, only what still matters later waits.
            if isPanicked, peek.duration != nil { return }
            peeks.append(peek)
        case .dismissPeek(let id):
            peeks.removeAll { $0.id == id }
            if heldNotice == id { heldNotice = nil }
        case .activities(let activities):
            self.activities = activities
        case .greet(let isGreeting):
            self.isGreeting = isGreeting && !isPanicked
        case .permission(let kind):
            permission = kind
        case .panic:
            isPanicked = true
            isGreeting = false
            isExpanded = false
            isPinned = false
            keyboard = .away
            peeks = []
            heldNotice = nil
        }
    }

    private mutating func open(_ route: NotchRoute) {
        // The notices move into the panel, away from the pointer.
        if !isExpanded { heldNotice = nil }
        if opensWithKeyboard {
            if !isExpanded { keyboard = .opened }
        } else if !isExpanded || route.tab != self.route.tab {
            // What was being written stays behind on the other screen.
            keyboard = .away
        }
        isPanicked = false
        isGreeting = false
        isExpanded = true
        self.route = route
    }

    private mutating func close() {
        if isExpanded { heldNotice = nil }
        isExpanded = false
        isPinned = false
        keyboard = .away
    }
}
