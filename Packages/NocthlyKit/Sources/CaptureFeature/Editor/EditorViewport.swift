import CoreGraphics
import NocthlyCore
import NocthlyDesign

/// Which part of the image is on screen and how large. Maps between the points of the view, y down, and the
/// pixels of the image.
nonisolated struct EditorViewport: Hashable, Sendable {
    /// Free space around the image when it fits. Below it is where the tools float.
    struct Insets: Hashable, Sendable {
        var top: CGFloat = 16
        var sides: CGFloat = 16
        var bottom: CGFloat = 16
    }

    static let maximumMagnification: CGFloat = 16

    /// The part of the image on show, in its pixels: the crop, or everything while cropping.
    private(set) var visible: CGRect
    private(set) var container: CGSize = .zero
    private(set) var insets: Insets
    /// Pixels per point of the capture. At 100% it has the size it had on its display.
    let imageScale: CGFloat
    /// Points per pixel.
    private(set) var zoom: CGFloat = 1
    /// Where the top left corner of `visible` lands.
    private(set) var offset: CGPoint = .zero
    /// Follows the size of the view until the person zooms.
    private(set) var isFitting = true

    init(visible: CGRect, imageScale: CGFloat, insets: Insets = Insets()) {
        self.visible = visible
        self.insets = insets
        self.imageScale = max(imageScale, 0.1)
        fit()
    }

    // MARK: Measures

    /// The whole image inside the margins, never larger than it was on its display.
    var fittingZoom: CGFloat {
        let room = CGSize(width: container.width - insets.sides * 2, height: container.height - insets.top - insets.bottom)
        guard visible.width > 0, visible.height > 0, room.width > 0, room.height > 0 else { return 1 / imageScale }
        return min(room.width / visible.width, room.height / visible.height, 1 / imageScale)
    }

    var zoomRange: ClosedRange<CGFloat> {
        let lowest = min(fittingZoom, 0.25 / imageScale)
        return lowest...max(lowest, Self.maximumMagnification / imageScale)
    }

    /// 100 when a pixel of the image takes a pixel of its display.
    var percent: Int { Int((zoom * imageScale * 100).rounded()) }

    /// Where the visible part is drawn.
    var frame: CGRect {
        CGRect(origin: offset, size: CGSize(width: visible.width * zoom, height: visible.height * zoom))
    }

    /// False when everything is already in sight.
    var canPan: Bool {
        frame.width + insets.sides * 2 > container.width + 0.5 || frame.height + insets.top + insets.bottom > container.height + 0.5
    }

    // MARK: Mapping

    func toImage(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - offset.x) / zoom + visible.minX, y: (point.y - offset.y) / zoom + visible.minY)
    }

    func toView(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - visible.minX) * zoom + offset.x, y: (point.y - visible.minY) * zoom + offset.y)
    }

    func toView(_ rect: CGRect) -> CGRect {
        CGRect(origin: toView(rect.origin), size: CGSize(width: rect.width * zoom, height: rect.height * zoom))
    }

    /// A length on screen, in pixels of the image.
    func toImage(length: CGFloat) -> CGFloat { length / zoom }

    // MARK: Changes

    mutating func fit() {
        isFitting = true
        zoom = fittingZoom
        settle()
    }

    mutating func resize(to size: CGSize) {
        guard size != container else { return }
        let center = toImage(CGPoint(x: container.width / 2, y: container.height / 2))
        let hadSize = container.width > 0 && container.height > 0
        container = size
        if isFitting || !hadSize { return fit() }
        zoom = min(max(zoom, zoomRange.lowerBound), zoomRange.upperBound)
        place(center, at: CGPoint(x: size.width / 2, y: size.height / 2))
    }

    mutating func place(_ insets: Insets) {
        guard insets != self.insets else { return }
        self.insets = insets
        if isFitting { fit() } else { settle() }
    }

    mutating func show(_ visible: CGRect) {
        guard visible != self.visible else { return }
        self.visible = visible
        fit()
    }

    /// - Parameter anchor: the point of the view that stays still.
    mutating func zoom(to value: CGFloat, around anchor: CGPoint) {
        let fixed = toImage(anchor)
        zoom = min(max(value, zoomRange.lowerBound), zoomRange.upperBound)
        isFitting = abs(zoom - fittingZoom) < 0.0001
        place(fixed, at: anchor)
    }

    mutating func zoom(by factor: CGFloat, around anchor: CGPoint? = nil) {
        zoom(to: zoom * factor, around: anchor ?? CGPoint(x: container.width / 2, y: container.height / 2))
    }

    mutating func pan(by delta: CGSize) {
        offset.x += delta.width
        offset.y += delta.height
        settle()
    }

    private mutating func place(_ point: CGPoint, at target: CGPoint) {
        offset.x = target.x - (point.x - visible.minX) * zoom
        offset.y = target.y - (point.y - visible.minY) * zoom
        settle()
    }

    /// Centres what fits and keeps what does not from being pushed out of sight.
    private mutating func settle() {
        func settled(_ value: CGFloat, _ length: CGFloat, _ room: CGFloat, _ before: CGFloat, _ after: CGFloat) -> CGFloat {
            if length + before + after <= room + 0.01 { return (before + (room - before - after - length) / 2).rounded() }
            return min(before, max(room - length - after, value))
        }
        offset.x = settled(offset.x, visible.width * zoom, container.width, insets.sides, insets.sides)
        offset.y = settled(offset.y, visible.height * zoom, container.height, insets.top, insets.bottom)
    }
}

nonisolated enum EditorMetrics {
    static let minimumWindow = CGSize(width: 760, height: 480)
    static let windowHeader: CGFloat = 44
    static let strip: CGFloat = 40
    static let stripMargin: CGFloat = 12

    static let windowInsets = EditorViewport.Insets(top: 4, sides: 16, bottom: strip + stripMargin * 2)
    static let panelInsets = EditorViewport.Insets(top: 8, sides: NTheme.Space.inset, bottom: strip + stripMargin * 2)

    /// A window in which the capture shows at its real size, when that is reasonable.
    static func windowSize(forImage points: CGSize) -> CGSize {
        CGSize(
            width: min(max(points.width + windowInsets.sides * 2, 800), 1240).rounded(),
            height: min(max(points.height + windowInsets.top + windowInsets.bottom + windowHeader, 540), 860).rounded()
        )
    }

    /// The panel gives the picture all the height it can use.
    static func panelHeight(forImage points: CGSize, header: CGFloat) -> CGFloat {
        guard points.width > 0, points.height > 0 else { return NotchLayout.size(for: .captures(capture: nil)).height }
        let width = min(points.width, NotchLayout.panelWidth - panelInsets.sides * 2)
        let height = points.height * width / points.width
        return max(320, header + panelInsets.top + height + panelInsets.bottom)
    }
}
