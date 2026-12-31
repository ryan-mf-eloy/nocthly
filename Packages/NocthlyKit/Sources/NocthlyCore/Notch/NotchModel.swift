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

    /// The height the open screen asked for. `nil` is the usual one of its route.
    public private(set) var panelHeight: CGFloat?

    /// Called when the open screen asks for another height. Set by the window layer.
    @ObservationIgnored public var onFit: (() -> Void)?
    /// Called after every change, with the previous phase. Set by the window layer.
    @ObservationIgnored public var onChange: ((NotchPhase) -> Void)?
    /// Called when the user picks a peek action.
    @ObservationIgnored public var onPeekAction: ((Peek, Peek.Action) -> Void)?
    @ObservationIgnored private var clock: (peek: Peek, task: Task<Void, Never>)?
    @ObservationIgnored private var greeting: Task<Void, Never>?

    public init() {}

    public func send(_ event: NotchState.Event) {
        if case .show(let peek) = event, peek.id == clock?.peek.id { stopClock() }
        change { $0.handle(event) }
    }

    /// Keeps the notice in front where it is, and its time stopped, while the pointer is over it.
    public func holdNotice(_ isHeld: Bool) {
        let id = isHeld ? state.notice?.id : nil
        if state.heldNotice != id { change { $0.heldNotice = id } }
    }

    /// Makes the panel as tall as its content needs, with a spring. It goes back to the usual height by itself when
    /// another screen opens or the panel closes.
    /// - Parameter height: from the top of the screen, the header included. `nil` for the usual one.
    public func fitPanel(height: CGFloat?) {
        guard case .expanded = state.phase else { return }
        let range = NotchLayout.panelHeights
        let new = height.map { min(max($0.rounded(.up), range.lowerBound), range.upperBound) }
        guard new != panelHeight else { return }
        panelHeight = new
        onFit?()
    }

    /// The face looks out from beside the closed notch and goes back in: at launch, and when the first run ends. It
    /// tells the person where the app went and which keys bring it back.
    public func greet(for duration: Duration = .seconds(2.2)) {
        greeting?.cancel()
        send(.greet(true))
        greeting = Task { [weak self] in
            try? await Task.sleep(for: duration)
            if !Task.isCancelled { self?.send(.greet(false)) }
        }
    }

    private func change(_ body: (inout NotchState) -> Void) {
        var next = state
        body(&next)
        // Whoever observes the state draws again on every write.
        guard next != state else { return }
        let previous = state.phase
        state = next
        if panelHeight != nil, !previous.isSameScreen(as: next.phase) { panelHeight = nil }
        runClock()
        if state.phase != previous { onChange?(previous) }
    }

    /// The time of a notice counts from when it is in front, not while it waits behind another.
    private func runClock() {
        let running = state.notice.flatMap { $0.id == state.heldNotice ? nil : $0 }
        guard clock?.peek != running else { return }
        stopClock()
        guard let peek = running, let duration = peek.duration else { return }
        clock = (peek, Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            if !Task.isCancelled { self?.send(.dismissPeek(id: peek.id)) }
        })
    }

    private func stopClock() {
        clock?.task.cancel()
        clock = nil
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
