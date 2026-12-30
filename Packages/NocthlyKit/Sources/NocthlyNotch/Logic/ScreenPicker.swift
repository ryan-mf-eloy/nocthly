import CoreGraphics

nonisolated struct ScreenCandidate: Equatable, Sendable {
    var id: UInt32
    var frame: CGRect
    var hasNotch: Bool

    /// `CGRect.contains` leaves out the top row of pixels, which is exactly where the notch is.
    func hasPointer(at point: CGPoint) -> Bool {
        point.x >= frame.minX && point.x < frame.maxX && point.y > frame.minY && point.y <= frame.maxY
    }
}

nonisolated enum ScreenPicker {
    /// - Parameters:
    ///   - screens: in system order, the one with the menu bar first.
    ///   - current: where the notch is now. It may have been unplugged.
    ///   - isOpening: the pointer only chooses the screen when the notch is about to appear, so an open
    ///     panel never jumps to another screen by itself.
    static func pick(
        from screens: [ScreenCandidate], current: UInt32?, pointer: CGPoint, followsPointer: Bool, isOpening: Bool
    ) -> UInt32? {
        guard followsPointer else {
            return (screens.first(where: \.hasNotch) ?? screens.first)?.id
        }
        let stillThere = screens.first { $0.id == current }
        if let stillThere, !isOpening { return stillThere.id }
        return (screens.first { $0.hasPointer(at: pointer) } ?? stillThere ?? screens.first)?.id
    }
}
