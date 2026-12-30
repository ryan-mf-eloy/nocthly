import CoreGraphics

/// Where the self-test puts its squares and which piece of the screen it captures.
nonisolated struct StealthProbeLayout: Equatable, Sendable {
    /// Window frames in screen coordinates, origin at the bottom left.
    let control: CGRect
    let sentinel: CGRect
    /// In the display's own coordinates, origin at its top left, as ScreenCaptureKit expects.
    let capture: CGRect

    /// - Parameter visible: the screen without the menu bar and the Dock.
    init(screen: CGRect, visible: CGRect) {
        let side: CGFloat = 32, margin: CGFloat = 32
        let origin = CGPoint(x: visible.maxX.rounded(.down) - side - margin, y: visible.minY.rounded(.up) + margin)
        control = CGRect(origin: origin, size: CGSize(width: side, height: side))
        sentinel = CGRect(x: origin.x + side / 2, y: origin.y, width: side / 2, height: side)
        let area = control.insetBy(dx: -margin, dy: -margin)
        capture = CGRect(
            x: area.minX - screen.minX, y: screen.maxY - area.maxY, width: area.width, height: area.height
        )
    }

    func pixels(in frame: CGRect, scale: CGFloat) -> Int { Int(frame.width * scale) * Int(frame.height * scale) }
}
