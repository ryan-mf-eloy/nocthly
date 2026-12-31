import CoreGraphics
import Foundation

/// Two fingers over the notch: sideways to the next or the previous screen, or back from a detail, up to close the panel
/// and down to open it. Everything follows the fingers, and nothing happens until they have gone far enough.
///
/// Pure: the window layer feeds it the events of the trackpad and does what it answers.
nonisolated struct PanelSwipe: Equatable, Sendable {
    /// What is under the fingers when they start, and where they may lead.
    struct Ground: Equatable, Sendable {
        /// A list or a text that moves with the fingers. It has them for itself.
        var scrollsSideways = false
        var scrollsVertically = false
        /// There is a screen to the left, or a way back.
        var hasPrevious = true
        var hasNext = true
        var canClose = true
        /// The panel is closed, and they are over the notch.
        var canOpen = false

        /// The closed notch: there is nothing to do with it but pull it down.
        static let closed = Ground(scrollsSideways: true, hasPrevious: false, hasNext: false, canClose: false, canOpen: true)
    }

    enum Goal: Equatable, Sendable { case previous, next, close, open }

    enum Answer: Equatable, Sendable {
        /// Too early to tell. The event is kept.
        case wait
        /// Not a gesture of the panel: the views get this event and the ones that were kept.
        case leave
        /// The content is this far from its place, to the right when positive.
        case slide(CGFloat)
        /// The bottom of the panel is this far above its place.
        case lift(CGFloat)
        /// The bottom of the closed notch is this far below its place.
        case drop(CGFloat)
    }

    /// Travel that tells one direction from the other.
    static let start: CGFloat = 7
    /// Travel that is enough by itself.
    static let sideways: CGFloat = 80
    static let up: CGFloat = 56
    static let down: CGFloat = 56
    /// Coming back above this takes `down` back. The space between the two keeps a trembling hand from going to and fro.
    static let downAgain: CGFloat = 42
    /// A quick flick is enough with less.
    static let flick: CGFloat = 480
    static let flickTravel: CGFloat = 22
    /// Fingers that rest for this long have no speed any more, whatever they had before.
    static let rest: TimeInterval = 0.1
    /// The furthest the content goes when there is nothing on that side.
    static let wall: CGFloat = 26
    /// The furthest the edge of the panel goes up, or that of the notch down, while it is held.
    static let reach: CGFloat = 170

    private enum Way { case unknown, sideways, up, down, none }

    let ground: Ground
    private var way = Way.unknown
    /// Where the fingers are, from where they started. Up is negative.
    private var travel = CGSize.zero
    /// Points per second, smoothed. `nil` until two events tell it.
    private var pace: CGSize?
    private var speed: CGSize { pace ?? .zero }
    private var lastTime: TimeInterval?
    /// The notch came down far enough to open by the distance alone. It opens too, without this, with a quick flick.
    private(set) var isLow = false

    init(ground: Ground) { self.ground = ground }

    /// - Parameters: how far the fingers moved since the last event, right and down when positive.
    mutating func move(x: CGFloat, y: CGFloat, at time: TimeInterval) -> Answer {
        travel.width += x
        travel.height += y
        decide()
        if let lastTime, time > lastTime {
            let interval = CGFloat(time - lastTime)
            let now = CGSize(width: x / interval, height: y / interval)
            let last = interval < Self.rest ? pace : nil
            pace = last.map {
                CGSize(width: 0.6 * $0.width + 0.4 * now.width, height: 0.6 * $0.height + 0.4 * now.height)
            } ?? now
        }
        lastTime = time
        isLow = way == .down && travel.height >= (isLow ? Self.downAgain : Self.down)
        switch way {
        case .unknown: return .wait
        case .none: return .leave
        case .sideways: return .slide(offset)
        case .up: return .lift(offset)
        case .down: return .drop(offset)
        }
    }

    /// What happens if the fingers leave now. The trackpad ticks each time this changes, and with `isLow` on the way down.
    var goal: Goal? {
        switch way {
        case .sideways:
            let isFar = abs(travel.width) >= Self.sideways
            let isFlick = abs(speed.width) >= Self.flick && abs(travel.width) >= Self.flickTravel
                && speed.width * travel.width > 0
            guard isFar || isFlick else { return nil }
            return travel.width > 0 ? (ground.hasPrevious ? .previous : nil) : (ground.hasNext ? .next : nil)
        case .up:
            let isFlick = -speed.height >= Self.flick && -travel.height >= Self.flickTravel
            return -travel.height >= Self.up || isFlick ? .close : nil
        case .down:
            return isLow || (speed.height >= Self.flick && travel.height >= Self.flickTravel) ? .open : nil
        case .unknown, .none:
            return nil
        }
    }

    private mutating func decide() {
        guard way == .unknown else { return }
        let x = abs(travel.width), y = abs(travel.height)
        guard max(x, y) >= Self.start else { return }
        if x > y * 1.3 {
            way = ground.scrollsSideways ? .none : .sideways
        } else if travel.height < 0, y > x * 1.3, ground.canClose, !ground.scrollsVertically {
            way = .up
        } else if travel.height > 0, y > x, ground.canOpen {
            way = .down
        } else {
            way = .none
        }
    }

    private var offset: CGFloat {
        if way == .up { return Self.eased(max(-travel.height, 0), limit: Self.reach) }
        if way == .down { return Self.eased(max(travel.height, 0), limit: Self.reach) }
        let isOpen = travel.width > 0 ? ground.hasPrevious : ground.hasNext
        let distance = Self.eased(abs(travel.width), limit: isOpen ? 260 : Self.wall)
        return travel.width < 0 ? -distance : distance
    }

    /// Follows the fingers one to one at first and gets heavier towards the limit.
    static func eased(_ distance: CGFloat, limit: CGFloat) -> CGFloat {
        limit * (1 - exp(-distance / limit))
    }
}

/// Two fingers coming together over the panel close it.
nonisolated struct PanelPinch: Equatable, Sendable {
    /// Sum of the magnifications that is enough.
    static let enough: CGFloat = -0.22
    private var total: CGFloat = 0

    /// - Returns: how far the bottom of the panel goes up.
    mutating func move(by magnification: CGFloat) -> CGFloat {
        total += magnification
        return PanelSwipe.eased(max(-total, 0) * 260, limit: PanelSwipe.reach)
    }

    var closes: Bool { total <= Self.enough }
}
