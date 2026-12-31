import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import NocthlyCore
import NocthlyDesign

/// Where things are in the player, from the height of the camera housing.
nonisolated struct PlayerLayout: Hashable, Sendable {
    static let top: CGFloat = 12
    static let bottom: CGFloat = 24
    /// Between the cover and what is beside it.
    static let gap: CGFloat = 28

    /// Of the cover, and of everything beside it.
    let height: CGFloat

    init(notchHeight: CGFloat) {
        let header = max(notchHeight, 30) + NTheme.Space.xs
        height = max(NotchLayout.size(for: .player).height - header - Self.top - Self.bottom, 160)
    }

    /// A square for what is heard, and the shape of the picture for what is seen.
    /// - Parameter ratio: width over height of the picture. `nil` without one.
    func cover(for kind: NowPlaying.Kind, ratio: Double?) -> CGSize {
        guard kind == .video else { return CGSize(width: height, height: height) }
        let ratio = min(max(ratio ?? 16 / 9, 9 / 16), 2.4)
        // The controls of a video need this much beside it.
        let width = min((height * ratio).rounded(), (height * 16 / 9).rounded())
        return CGSize(width: width, height: min((width / ratio).rounded(), height))
    }
}
