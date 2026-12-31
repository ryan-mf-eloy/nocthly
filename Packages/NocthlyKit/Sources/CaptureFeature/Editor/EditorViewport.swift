import CoreGraphics

/// Which part of the image is on screen and how large. Maps between the points of the view, y down, and the
/// pixels of the image.
nonisolated struct EditorViewport: Hashable, Sendable {
    /// Free space around the image when it fits.
    static let margin: CGFloat = 16
    static let maximumMagnification: CGFloat = 16

    /// The part of the image on show, in its pixels: the crop, or everything while cropping.
    private(set) var visible: CGRect
    private(set) var container: CGSize = .zero
    /// Pixels per point of the capture. At 100% it has the size it had on its display.
    let imageScale: CGFloat
    /// Points per pixel.
    private(set) var zoom: CGFloat = 1
    /// Where the top left corner of `visible` lands.
    private(set) var offset: CGPoint = .zero
    /// Follows the size of the view until the person zooms.
    private(set) var isFitting = true

    init(visible: CGRect, imageScale: CGFloat) {
        self.visible = visible
        self.imageScale = max(imageScale, 0.1)
        fit()
    }

    // MARK: Measures

    /// The whole image inside the margins, never larger than it was on its display.
    var fittingZoom: CGFloat {
        let room = CGSize(width: container.width - Self.margin * 2, height: container.height - Self.margin * 2)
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
    var canPan: Bool { frame.width > container.width + 0.5 || frame.height > container.height + 0.5 }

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
        func settled(_ value: CGFloat, _ length: CGFloat, _ room: CGFloat) -> CGFloat {
            if length + Self.margin * 2 <= room { return ((room - length) / 2).rounded() }
            return min(Self.margin, max(room - length - Self.margin, value))
        }
        offset.x = settled(offset.x, visible.width * zoom, container.width)
        offset.y = settled(offset.y, visible.height * zoom, container.height)
    }
}

nonisolated enum EditorMetrics {
    static let minimumWindow = CGSize(width: 800, height: 480)
    static let toolbarHeight: CGFloat = 44
    static let windowHeader: CGFloat = 44

    /// A window in which the capture shows at its real size, when that is reasonable.
    static func windowSize(forImage points: CGSize) -> CGSize {
        let margins = EditorViewport.margin * 2
        return CGSize(
            width: min(max(points.width + margins, 860), 1240).rounded(),
            height: min(max(points.height + margins + windowHeader + toolbarHeight + 12, 560), 860).rounded()
        )
    }
}
