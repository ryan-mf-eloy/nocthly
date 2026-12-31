import CoreGraphics
import Foundation
import NocthlyCore

/// The logic of the area picker, without any window or view.
///
/// Feed it pointer and key events in the shared coordinate system of `CaptureDisplay`, draw what its properties
/// say and act on the outcome. A region belongs to the display where its drag began.
public struct RegionSelection: Hashable, Sendable {
    public enum Mode: Hashable, Sendable { case region, window }

    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        /// Shift: a square while drawing, the same proportions while resizing.
        public static let keepsAspect = Modifiers(rawValue: 1)
        /// Command: ignores window edges.
        public static let ignoresSnapping = Modifiers(rawValue: 2)
    }

    public enum Event: Hashable, Sendable {
        case pointerMoved(CGPoint)
        case pointerDown(CGPoint)
        case pointerDragged(CGPoint)
        case pointerUp(CGPoint)
        case modifiersChanged(Modifiers)
        /// During a drag, holding Space moves the area. Otherwise it switches between area and window.
        case spaceDown
        case spaceUp
        /// Arrow keys, in points.
        case nudge(dx: CGFloat, dy: CGFloat)
        /// Return, or the capture button.
        case confirm
        /// Esc
        case cancel
    }

    public enum Outcome: Hashable, Sendable {
        /// Nothing to redraw.
        case unchanged
        case updated
        case confirmed(CaptureTarget)
        case cancelled
    }

    /// What a press at some point would do; also tells which pointer to show.
    public enum Hit: Hashable, Sendable {
        case handle(RectHandle)
        case inside
        case outside
    }

    private enum Drag: Hashable, Sendable {
        case drawing(anchor: CGPoint)
        case resizing(RectHandle, from: CGRect)
        case moving(from: CGRect, pointer: CGPoint)
    }

    /// Space held in the middle of a drag.
    private struct Shift: Hashable, Sendable {
        var pointer: CGPoint
        var rect: CGRect
        var drag: Drag
    }

    // MARK: Configuration

    public let displays: [CaptureDisplay]
    /// Front to back.
    public let windows: [CapturableWindow]
    /// True captures as soon as the button is released. False keeps the area on screen, adjustable, until `confirm`.
    public var confirmsOnRelease: Bool
    /// Distance in points at which an edge sticks to a window or to the display.
    public var snapDistance: CGFloat = 8
    /// Anything smaller, in points, is a click and not an area.
    public var minimumSide: CGFloat = 5

    // MARK: State

    public private(set) var mode: Mode
    public private(set) var pointer: CGPoint
    public private(set) var modifiers: Modifiers = []
    /// The chosen area in the shared system.
    public private(set) var rect: CGRect?
    /// The display that owns `rect`.
    public private(set) var displayID: UInt32?
    private var drag: Drag?
    private var shift: Shift?

    public init(
        displays: [CaptureDisplay], windows: [CapturableWindow] = [], mode: Mode = .region,
        pointer: CGPoint = .zero, confirmsOnRelease: Bool = true
    ) {
        self.displays = displays
        self.windows = windows
        self.mode = mode
        self.pointer = pointer
        self.confirmsOnRelease = confirmsOnRelease
    }

    // MARK: What to draw

    public var isDragging: Bool { drag != nil }

    /// The display under the pointer, or the closest one.
    public var pointerDisplay: CaptureDisplay? { display(near: pointer) }

    /// The window a click would capture. Only in window mode.
    public var highlightedWindow: CapturableWindow? {
        mode == .window ? window(at: pointer) : nil
    }

    /// The part of the chosen area on `display`, in that display's own points.
    public func localRect(on display: CaptureDisplay) -> CGRect? {
        guard let rect, displayID == display.id else { return nil }
        return display.local(rect)
    }

    /// The size the capture will have.
    public var pixelSize: PixelSize? {
        guard case .region(_, let area)? = target, let scale = owner?.scale else { return nil }
        return PixelSize(points: area.size, scale: scale)
    }

    /// The square of pixels to enlarge in the magnifier, counted from the top left corner of `pointerDisplay`.
    /// It may reach outside the display near its edges.
    public func magnifierArea(radius: Int) -> CGRect? {
        guard let display = pointerDisplay else { return nil }
        let center = display.pixel(at: pointer)
        let side = CGFloat(radius * 2 + 1)
        return CGRect(x: center.x - CGFloat(radius), y: center.y - CGFloat(radius), width: side, height: side)
    }

    /// The chosen area as something `CaptureService` can capture, aligned to whole pixels.
    public var target: CaptureTarget? {
        guard let rect, let owner, rect.width >= minimumSide, rect.height >= minimumSide else { return nil }
        let bounds = CGRect(origin: .zero, size: owner.frame.size)
        guard let area = owner.local(rect).pixelAligned(scale: owner.scale, within: bounds) else { return nil }
        return .region(displayID: owner.id, rect: area)
    }

    public func hit(at point: CGPoint, tolerance: CGFloat = 8) -> Hit {
        guard mode == .region, let rect else { return .outside }
        if let handle = RectHandle.at(point, of: rect, tolerance: tolerance) { return .handle(handle) }
        return rect.contains(point) ? .inside : .outside
    }

    // MARK: Events

    public mutating func handle(_ event: Event) -> Outcome {
        switch event {
        case .pointerMoved(let point):
            pointer = point
            return .updated
        case .pointerDown(let point):
            pointer = point
            guard mode == .region else { return .unchanged }
            press(at: point)
            return .updated
        case .pointerDragged(let point):
            pointer = point
            updateDrag()
            return .updated
        case .pointerUp(let point):
            pointer = point
            return release()
        case .modifiersChanged(let new):
            guard new != modifiers else { return .unchanged }
            modifiers = new
            updateDrag()
            return drag == nil ? .unchanged : .updated
        case .spaceDown:
            return pressSpace()
        case .spaceUp:
            guard let shift else { return .unchanged }
            self.shift = nil
            drag = shifted(shift)
            return .updated
        case .nudge(let dx, let dy):
            guard drag == nil, let rect, let owner else { return .unchanged }
            self.rect = rect.offsetBy(dx: dx, dy: dy).moved(inside: owner.frame)
            return .updated
        case .confirm:
            if mode == .window { return highlightedWindow.map { .confirmed(.window(id: $0.id)) } ?? .unchanged }
            guard drag == nil, let target else { return .unchanged }
            return .confirmed(target)
        case .cancel:
            clear()
            return .cancelled
        }
    }

    private mutating func press(at point: CGPoint) {
        shift = nil
        if let rect {
            switch hit(at: point) {
            case .handle(let handle):
                drag = .resizing(handle, from: rect)
                return
            case .inside:
                drag = .moving(from: rect, pointer: point)
                return
            case .outside:
                break
            }
        }
        guard let display = display(near: point) else { return }
        displayID = display.id
        let anchor = snapped(point.clamped(to: display.frame), on: display)
        rect = CGRect(origin: anchor, size: .zero)
        drag = .drawing(anchor: anchor)
    }

    private mutating func updateDrag() {
        guard let drag, let owner else { return }
        if let shift {
            rect = shift.rect.offsetBy(dx: pointer.x - shift.pointer.x, dy: pointer.y - shift.pointer.y).moved(inside: owner.frame)
            return
        }
        let keepsAspect = modifiers.contains(.keepsAspect)
        let point = pointer.clamped(to: owner.frame)
        switch drag {
        case .drawing(let anchor):
            let corner = keepsAspect ? point : snapped(point, on: owner)
            rect = .spanning(anchor, corner, aspectRatio: keepsAspect ? 1 : nil, within: owner.frame)
        case .resizing(let handle, let start):
            let ratio = keepsAspect && start.height > 0 ? start.width / start.height : nil
            let corner = keepsAspect ? point : snapped(point, on: owner)
            rect = start.resized(dragging: handle, to: corner, aspectRatio: ratio, minimum: minimumSide, within: owner.frame)
        case .moving(let start, let origin):
            rect = start.offsetBy(dx: pointer.x - origin.x, dy: pointer.y - origin.y).moved(inside: owner.frame)
        }
    }

    private mutating func release() -> Outcome {
        guard mode == .region else {
            return highlightedWindow.map { .confirmed(.window(id: $0.id)) } ?? .unchanged
        }
        guard drag != nil else { return .unchanged }
        updateDrag()
        drag = nil
        shift = nil
        guard let target else {
            clear()
            return .updated
        }
        return confirmsOnRelease ? .confirmed(target) : .updated
    }

    private mutating func pressSpace() -> Outcome {
        if let drag, let rect {
            // Key repeat sends this again while Space is held.
            guard shift == nil else { return .unchanged }
            shift = Shift(pointer: pointer, rect: rect, drag: drag)
            return .updated
        }
        clear()
        mode = mode == .region ? .window : .region
        return .updated
    }

    /// The drag to go on with after Space is released, displaced as much as the area was.
    private func shifted(_ shift: Shift) -> Drag {
        guard let rect else { return shift.drag }
        let offset = rect.origin - shift.rect.origin
        return switch shift.drag {
        case .drawing(let anchor): .drawing(anchor: anchor + offset)
        case .resizing(let handle, let start): .resizing(handle, from: start.offsetBy(dx: offset.width, dy: offset.height))
        case .moving: .moving(from: rect, pointer: pointer)
        }
    }

    private mutating func clear() {
        rect = nil
        displayID = nil
        drag = nil
        shift = nil
    }

    // MARK: Displays and windows

    private var owner: CaptureDisplay? { displays.first { $0.id == displayID } }

    private func display(near point: CGPoint) -> CaptureDisplay? {
        displays.first { $0.frame.contains(point) }
            ?? displays.min { point.clamped(to: $0.frame).distance(to: point) < point.clamped(to: $1.frame).distance(to: point) }
    }

    private func window(at point: CGPoint) -> CapturableWindow? {
        windows.first { $0.frame.contains(point) }
    }

    private func snapped(_ point: CGPoint, on display: CaptureDisplay) -> CGPoint {
        guard !modifiers.contains(.ignoresSnapping), snapDistance > 0 else { return point }
        var columns = [display.frame.minX, display.frame.maxX]
        var rows = [display.frame.minY, display.frame.maxY]
        for window in windows {
            let frame = window.frame
            guard frame.insetBy(dx: -snapDistance, dy: -snapDistance).contains(point), frame.width > 2, frame.height > 2 else { continue }
            // Only edges that can be seen: right inside them, no other window may be in front.
            let level = min(max(point.y, frame.minY + 1), frame.maxY - 1)
            let column = min(max(point.x, frame.minX + 1), frame.maxX - 1)
            for x in [frame.minX, frame.maxX] where self.window(at: CGPoint(x: x == frame.minX ? x + 1 : x - 1, y: level))?.id == window.id {
                columns.append(x)
            }
            for y in [frame.minY, frame.maxY] where self.window(at: CGPoint(x: column, y: y == frame.minY ? y + 1 : y - 1))?.id == window.id {
                rows.append(y)
            }
        }
        func nearest(_ value: CGFloat, _ candidates: [CGFloat]) -> CGFloat {
            guard let best = candidates.min(by: { abs($0 - value) < abs($1 - value) }), abs(best - value) <= snapDistance else { return value }
            return best
        }
        return CGPoint(x: nearest(point.x, columns), y: nearest(point.y, rows)).clamped(to: display.frame)
    }
}
