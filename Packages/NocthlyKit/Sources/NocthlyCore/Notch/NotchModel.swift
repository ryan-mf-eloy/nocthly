import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Observation

/// The notch as the screens see it: current state, and a way to ask for changes.
@MainActor
@Observable
public final class NotchModel {
    public private(set) var state = NotchState()
    /// Size of the disguise on the current screen.
    public var notchSize = CGSize(width: 190, height: 32)
    public var hasPhysicalNotch = false

    /// Called after every change, with the previous phase. Set by the window layer.
    @ObservationIgnored public var onChange: ((NotchPhase) -> Void)?
    /// Called when the user picks a peek action.
    @ObservationIgnored public var onPeekAction: ((Peek, Peek.Action) -> Void)?

    public init() {}

    public func send(_ event: NotchState.Event) {
        let previous = state.phase
        state.handle(event)
        if case .show(let peek) = event, let duration = peek.duration {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(duration))
                self?.send(.dismissPeek(id: peek.id))
            }
        }
        if state.phase != previous { onChange?(previous) }
    }

    public func choose(_ action: Peek.Action, on peek: Peek) {
        onPeekAction?(peek, action)
        send(.dismissPeek(id: peek.id))
    }

    public var isPinned: Bool {
        get { state.isPinned }
        set { state.isPinned = newValue }
    }

    public var closesOnOutsideClick: Bool {
        get { state.closesOnOutsideClick }
        set { state.closesOnOutsideClick = newValue }
    }
}
