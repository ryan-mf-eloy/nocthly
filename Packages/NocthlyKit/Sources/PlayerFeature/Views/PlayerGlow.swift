import NocthlyDesign
import SwiftUI

/// The light of the cover on the panel. It has no shape of its own: it comes up from below and is black again before
/// the edges and before the camera, so the panel stays one piece with the hardware.
struct PlayerGlow: View {
    let colors: CoverColors
    /// Dimmed while paused.
    let isLit: Bool

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                let size = proxy.size
                ZStack {
                    light(colors.third, at: UnitPoint(x: 0.55, y: 0.45), spread: CGSize(width: 0.9, height: 1.3), in: size)
                    light(colors.second, at: UnitPoint(x: 0.82, y: 0.78), spread: CGSize(width: 0.95, height: 1.5), in: size)
                    light(colors.first, at: UnitPoint(x: 0.24, y: 0.66), spread: CGSize(width: 1.05, height: 1.7), in: size)
                }
                .frame(width: size.width, height: size.height)
            }
            .id(colors)
            .transition(.opacity)
        }
        .mask { Self.fall(vertical: true).mask { Self.fall(vertical: false) } }
        .opacity(CoverColors.strength * (isLit ? 1 : 0.55))
        .animation(.easeInOut(duration: 0.9), value: colors)
        .animation(.easeInOut(duration: 0.5), value: isLit)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func light(_ color: NColorValue, at center: UnitPoint, spread: CGSize, in size: CGSize) -> some View {
        EllipticalGradient(stops: Self.stops(color), center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: size.width * spread.width, height: size.height * spread.height)
            .position(x: size.width * center.x, y: size.height * center.y)
    }

    /// Falls like light does. Two stops alone would show where it ends.
    private static func stops(_ color: NColorValue) -> [Gradient.Stop] {
        (0...8).map { index in
            let t = Double(index) / 8
            return Gradient.Stop(color: color.withOpacity((1 - t) * (1 - t) * (1 + 2 * t)).color, location: t)
        }
    }

    private static func fall(vertical: Bool) -> LinearGradient {
        let points: [(Double, Double)] = vertical
            ? [(0.12, 0), (0.24, 0.2), (0.42, 0.67), (0.6, 1), (0.72, 1), (0.86, 0.67), (1, 0)]
            : [(0, 0), (0.05, 0.4), (0.11, 0.8), (0.18, 1), (0.82, 1), (0.89, 0.8), (0.95, 0.4), (1, 0)]
        return LinearGradient(
            stops: points.map { Gradient.Stop(color: Color.black.opacity($0.1), location: $0.0) },
            startPoint: vertical ? .top : .leading, endPoint: vertical ? .bottom : .trailing
        )
    }
}
