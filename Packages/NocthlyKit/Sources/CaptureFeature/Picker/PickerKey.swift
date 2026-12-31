import CoreGraphics

/// What a key does in the overlay.
nonisolated enum PickerKey: Hashable, Sendable {
    case confirm
    case cancel
    case space
    case mode(CaptureMode)
    case switchPurpose
    case toggleMicrophone
    case toggleSystemAudio
    case toggleCountdown
    /// Arrows: one point, ten with Shift. With Option they change the size instead of the place.
    case arrow(dx: CGFloat, dy: CGFloat, resizes: Bool)

    init?(_ key: KeyInput) {
        let modifiers = key.modifiers
        let step: CGFloat = modifiers.contains(.shift) ? 10 : 1
        let resizes = modifiers.contains(.option)
        if let direction = key.direction {
            self = .arrow(dx: direction.dx * step, dy: direction.dy * step, resizes: resizes)
            return
        }
        switch key.code {
        case KeyInput.Code.return, KeyInput.Code.enter: self = .confirm
        case KeyInput.Code.escape: self = .cancel
        case KeyInput.Code.space: self = .space
        default:
            guard modifiers.isDisjoint(with: [.command, .control]) else { return nil }
            switch key.characters {
            case "1": self = .mode(.area)
            case "2": self = .mode(.window)
            case "3": self = .mode(.screen)
            case "r": self = .switchPurpose
            case "m": self = .toggleMicrophone
            case "s": self = .toggleSystemAudio
            case "t": self = .toggleCountdown
            default: return nil
            }
        }
    }
}
