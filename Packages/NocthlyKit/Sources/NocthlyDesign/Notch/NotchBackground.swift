import AppKit
import NocthlyCore
import SwiftUI

/// The surface behind everything, cut to the notch silhouette: solid black, or black that turns
/// translucent below the camera housing.
public struct NotchBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let appearance: AppSettings.Appearance
    private let topRadius: CGFloat
    private let bottomRadius: CGFloat
    private let notchHeight: CGFloat
    private let isActive: Bool

    /// - Parameters:
    ///   - notchHeight: height that stays opaque so the camera housing never shows.
    ///   - isActive: true while the panel is open. The blur only exists then; closed, this is plain black.
    public init(
        appearance: AppSettings.Appearance, topRadius: CGFloat, bottomRadius: CGFloat,
        notchHeight: CGFloat, isActive: Bool = true
    ) {
        self.appearance = appearance
        self.topRadius = topRadius
        self.bottomRadius = bottomRadius
        self.notchHeight = notchHeight
        self.isActive = isActive
    }

    public var body: some View {
        ZStack {
            if showsGradient {
                ZStack {
                    BehindWindowBlur()
                    GradientVeil(notchHeight: notchHeight, finalOpacity: BackgroundVeil.finalOpacity(appearance.translucency))
                }
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
            NTheme.panel.opacity(showsGradient ? 0 : 1)
        }
        .clipShape(NotchShape(topRadius: topRadius, bottomRadius: bottomRadius))
        .accessibilityHidden(true)
    }

    private var showsGradient: Bool {
        isActive && appearance.background == .gradient && !reduceTransparency
    }
}

/// The numbers of the gradient background.
nonisolated enum BackgroundVeil {
    /// 86% black at the least see-through setting, 40% at the most.
    static func finalOpacity(_ translucency: Double) -> Double {
        0.86 - 0.46 * min(max(translucency, 0), 1)
    }

    /// Opacities from the bottom of the notch to the bottom of the panel, eased so no edge is visible.
    static func stops(to finalOpacity: Double, count: Int = 8) -> [(location: Double, opacity: Double)] {
        (0...count).map { index in
            let position = Double(index) / Double(count)
            let eased = position * position * (3 - 2 * position)
            return (position, 1 - (1 - finalOpacity) * eased)
        }
    }
}

private struct GradientVeil: View {
    let notchHeight: CGFloat
    let finalOpacity: Double

    var body: some View {
        VStack(spacing: 0) {
            Color.black.frame(height: (notchHeight + 8).rounded(.up))
            LinearGradient(
                stops: BackgroundVeil.stops(to: finalOpacity).map {
                    Gradient.Stop(color: .black.opacity($0.opacity), location: $0.location)
                },
                startPoint: .top, endPoint: .bottom
            )
        }
    }
}

private struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        // Nocthly never becomes the active app, and an inactive blur turns flat grey.
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
