/// Where a permission is, as the person sees it.
public enum PermissionPhase: Hashable, Sendable {
    /// Not asked yet, or not known.
    case idle
    /// macOS's own question is on screen.
    case asking
    /// The switch is in System Settings, and the person is on the way or already there.
    case waiting
    case granted
    case blocked(PermissionBlock)

    public var isGranted: Bool { self == .granted }
    /// Something is going on, so a button for it would do nothing new.
    public var isBusy: Bool { self == .asking || self == .waiting }
}

public enum PermissionBlock: Hashable, Sendable {
    /// The answer was no. macOS does not ask again, only System Settings changes it.
    case denied
    /// It is on, and the app has to be opened again to use it.
    case needsReopening
}

public enum PermissionEvent: Hashable, Sendable {
    /// macOS is about to ask.
    case asked
    /// The question is gone, with or without an answer.
    case answered(PermissionStatus)
    case sentToSettings
    /// What a silent look says, at any moment.
    case read(PermissionStatus)
    case reopeningNeeded
    /// The person left System Settings, or gave up.
    case left
}

extension PermissionPhase {
    public func after(_ event: PermissionEvent) -> PermissionPhase {
        switch event {
        case .asked: .asking
        case .sentToSettings: .waiting
        case .reopeningNeeded: .blocked(.needsReopening)
        case .left: self == .waiting ? .blocked(.denied) : self
        case .answered(let status): Self.settled(status, before: .idle)
        case .read(let status): isBusy && status != .granted ? self : Self.settled(status, before: self)
        }
    }

    private static func settled(_ status: PermissionStatus, before: PermissionPhase) -> PermissionPhase {
        switch status {
        // A silent look only sees the switch, not whether this copy of the app may use it.
        case .granted: before == .blocked(.needsReopening) ? before : .granted
        case .denied: .blocked(.denied)
        // For the screen macOS never says no, only "not yet". What the person answered is remembered here.
        case .notDetermined, .unknown: before == .blocked(.denied) ? before : .idle
        }
    }

    /// The same in the words of the service, for whoever asked it directly.
    var status: PermissionStatus {
        switch self {
        case .granted: .granted
        case .blocked: .denied
        case .idle, .asking, .waiting: .notDetermined
        }
    }
}
