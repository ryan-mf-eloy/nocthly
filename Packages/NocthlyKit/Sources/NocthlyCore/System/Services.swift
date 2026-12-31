import Foundation

public protocol SecretStore: Sendable {
    func secret(for key: String) throws -> String?
    /// `nil` deletes the secret.
    func setSecret(_ value: String?, for key: String) throws
}

/// For tests and demos.
public final class InMemorySecretStore: SecretStore {
    private let values: MutexBox<[String: String]>
    public init(_ values: [String: String] = [:]) { self.values = MutexBox(values) }
    public func secret(for key: String) -> String? { values.withLock { $0[key] } }
    public func setSecret(_ value: String?, for key: String) { values.withLock { $0[key] = value } }
}

/// What macOS asks the person about. Speech is not one of them: `SpeechAnalyzer` works on this Mac and needs no permission.
public enum PermissionKind: String, CaseIterable, Codable, Sendable {
    case microphone, systemAudio, screenRecording, calendar, reminders

    /// macOS's own question cannot allow it. It leads to a switch in System Settings.
    public var isSwitchedInSettings: Bool { self == .screenRecording }
}

public enum PermissionStatus: String, Codable, Sendable {
    case granted, denied, notDetermined
    /// Nobody could tell, e.g. because the check itself failed.
    case unknown
}

/// The permissions as macOS has them. Screens ask through `AppServices.permissionCenter`, which also waits, guides and
/// tells every other screen.
public protocol PermissionsService: Sendable {
    /// Silent, and true now: also right after a change in System Settings.
    func status(of kind: PermissionKind) async -> PermissionStatus
    /// Shows macOS's own question while it still asks, and returns once it is gone. Opens System Settings by itself only
    /// when nothing else came up.
    func request(_ kind: PermissionKind) async -> PermissionStatus
    func openSettings(for kind: PermissionKind) async
    /// A permission or System Settings itself may have changed. Says no more than that.
    func changes() -> AsyncStream<Void>
    /// Whether the person is in System Settings.
    func isInSettings() async -> Bool
    /// Puts System Settings away after a grant, if it was opened for that and not by the person.
    func closeSettings() async
    /// It was allowed, but only for a copy of the app that starts from now on. Asked once, right after a grant.
    func needsReopening(for kind: PermissionKind) async -> Bool
}

extension PermissionsService {
    public func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    public func isInSettings() async -> Bool { false }
    public func closeSettings() async {}
    public func needsReopening(for kind: PermissionKind) async -> Bool { false }
}

/// The sound of other apps. macOS has no question to call and no answer to read for it: only a recording that starts
/// shows both, so whoever records also tells.
public protocol SystemAudioAccess: Sendable {
    /// `.notDetermined` until macOS asked once.
    func status() async -> PermissionStatus
    func request() async -> PermissionStatus
}

public struct CalendarEvent: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var calendarName: String
    /// "#RRGGBB"
    public var colorHex: String
    public var attendees: [String]
    public var joinURL: URL?
    public var location: String?
    /// The event in its calendar.
    public var url: URL?

    public init(
        id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, calendarName: String = "",
        colorHex: String = "#7C7CFF", attendees: [String] = [], joinURL: URL? = nil, location: String? = nil, url: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendarName = calendarName
        self.colorHex = colorHex
        self.attendees = attendees
        self.joinURL = joinURL
        self.location = location
        self.url = url
    }
}

public protocol CalendarService: Sendable {
    func events(from start: Date, to end: Date) async throws -> [CalendarEvent]
    func changes() -> AsyncStream<Void>
    func addReminder(title: String, notes: String?, due: Date?) async throws
}
