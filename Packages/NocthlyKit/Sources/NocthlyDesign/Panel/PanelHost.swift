import SwiftUI

extension View {
    /// The layer where menus, tooltips, confirmations and toasts are drawn, above everything and inside the same
    /// window. `nocthlyEnvironment` already includes it. Nested hosts do nothing.
    public func nPanelHost() -> some View {
        modifier(PanelHost())
    }
}

/// Something a view deep inside the panel wants drawn on top of the whole panel.
nonisolated struct PanelOverlay: Identifiable {
    enum Placement: Hashable, Sendable {
        /// Next to the view that asked, below it when there is room.
        case attached(PanelAttachment)
        /// Centred over a scrim.
        case modal
        /// Floating at the bottom edge.
        case bottom
    }

    var id: UUID
    var anchor: Anchor<CGRect>
    var placement: Placement
    var content: AnyView
    /// Called on a click outside. `nil` lets clicks through.
    var onOutsideClick: (@MainActor () -> Void)?
}

/// Which edge of the anchor an attached overlay lines up with.
nonisolated enum PanelAttachment: Hashable, Sendable {
    case leading, center, trailing
}

/// Where an attached overlay goes. Pure geometry.
nonisolated enum PanelPlacement {
    static let gap: CGFloat = 6
    static let margin: CGFloat = 8

    /// Room available on the better side of the anchor.
    static func maximumHeight(anchor: CGRect, container: CGSize) -> CGFloat {
        max(container.height - anchor.maxY, anchor.minY) - gap - margin
    }

    static func origin(anchor: CGRect, size: CGSize, container: CGSize, attachment: PanelAttachment) -> CGPoint {
        let x = switch attachment {
        case .leading: anchor.minX
        case .center: anchor.midX - size.width / 2
        case .trailing: anchor.maxX - size.width
        }
        let below = anchor.maxY + gap
        let above = anchor.minY - gap - size.height
        let fitsBelow = below + size.height <= container.height - margin
        let y = fitsBelow || container.height - anchor.maxY >= anchor.minY ? below : above
        return CGPoint(
            x: min(max(x, margin), max(container.width - size.width - margin, margin)),
            y: min(max(y, margin), max(container.height - size.height - margin, margin))
        )
    }
}

private nonisolated struct PanelOverlayKey: PreferenceKey {
    static var defaultValue: [PanelOverlay] { [] }
    static func reduce(value: inout [PanelOverlay], nextValue: () -> [PanelOverlay]) {
        value += nextValue()
    }
}

private nonisolated struct PanelHostKey: EnvironmentKey {
    static let defaultValue = false
}

nonisolated extension EnvironmentValues {
    var nHasPanelHost: Bool {
        get { self[PanelHostKey.self] }
        set { self[PanelHostKey.self] = newValue }
    }
}

private struct PanelHost: ViewModifier {
    @Environment(\.nHasPanelHost) private var isNested

    func body(content: Content) -> some View {
        if isNested {
            content
        } else {
            content
                .environment(\.nHasPanelHost, true)
                .overlayPreferenceValue(PanelOverlayKey.self) { overlays in
                    if !overlays.isEmpty {
                        GeometryReader { proxy in
                            ZStack {
                                ForEach(overlays) { overlay in PanelOverlayView(overlay: overlay, anchor: proxy[overlay.anchor]) }
                            }
                        }
                    }
                }
        }
    }
}

private struct PanelOverlayView: View {
    let overlay: PanelOverlay
    let anchor: CGRect

    var body: some View {
        ZStack {
            if let onOutsideClick = overlay.onOutsideClick {
                (overlay.placement == .modal ? NTheme.scrim : Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { onOutsideClick() }
                    .accessibilityHidden(true)
            }
            switch overlay.placement {
            case .attached(let attachment):
                AttachedLayout(anchor: anchor, attachment: attachment) { overlay.content }
            case .modal:
                overlay.content.padding(NTheme.Space.l)
            case .bottom:
                overlay.content
                    .padding(NTheme.Space.l)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
    }
}

private nonisolated struct AttachedLayout: Layout {
    var anchor: CGRect
    var attachment: PanelAttachment

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for subview in subviews {
            let offer = ProposedViewSize(
                width: max(bounds.width - 2 * PanelPlacement.margin, 0),
                height: max(PanelPlacement.maximumHeight(anchor: anchor, container: bounds.size), 0)
            )
            let size = subview.sizeThatFits(offer)
            let origin = PanelPlacement.origin(anchor: anchor, size: size, container: bounds.size, attachment: attachment)
            subview.place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
        }
    }
}

extension View {
    /// Draws `content` in the panel's top layer while presented.
    /// Without a host around it, falls back to an overlay on this very view.
    func panelOverlay(
        isPresented: Bool, placement: PanelOverlay.Placement, onOutsideClick: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping () -> some View
    ) -> some View {
        modifier(PanelOverlayRequest(
            isPresented: isPresented, placement: placement, onOutsideClick: onOutsideClick, overlay: content
        ))
    }
}

private struct PanelOverlayRequest<Overlay: View>: ViewModifier {
    @Environment(\.nHasPanelHost) private var hasHost
    @State private var id = UUID()
    let isPresented: Bool
    let placement: PanelOverlay.Placement
    let onOutsideClick: (@MainActor () -> Void)?
    @ViewBuilder let overlay: () -> Overlay

    func body(content: Content) -> some View {
        content
            // In the background, so overlays asked for by views inside `content` are kept.
            .background {
                if isPresented, hasHost {
                    Color.clear.anchorPreference(key: PanelOverlayKey.self, value: .bounds) { anchor in
                        [PanelOverlay(
                            id: id, anchor: anchor, placement: placement, content: AnyView(overlay()),
                            onOutsideClick: onOutsideClick
                        )]
                    }
                }
            }
            .overlay(alignment: fallbackAlignment) {
                if isPresented, !hasHost {
                    if case .attached = placement {
                        overlay().fixedSize().alignmentGuide(.top) { $0[.top] - PanelPlacement.gap }
                            .frame(height: 0, alignment: .top)
                    } else {
                        overlay().padding(NTheme.Space.m)
                    }
                }
            }
            .zIndex(isPresented && !hasHost ? 1 : 0)
    }

    private var fallbackAlignment: Alignment {
        switch placement {
        case .attached(.leading): .bottomLeading
        case .attached(.center), .bottom: .bottom
        case .attached(.trailing): .bottomTrailing
        case .modal: .center
        }
    }
}

extension View {
    /// The surface of everything that floats: opaque, hairline border, quick entrance.
    public func floatingSurface(cornerRadius: CGFloat = NTheme.Radius.control + 2) -> some View {
        modifier(FloatingSurface(cornerRadius: cornerRadius))
    }
}

private struct FloatingSurface: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isShown = false
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(NTheme.surfaceRaised, in: shape)
            .overlay { shape.strokeBorder(NTheme.surfaceActive) }
            .clipShape(shape)
            .opacity(isShown ? 1 : 0)
            .scaleEffect(isShown || reduceMotion ? 1 : 0.97)
            .onAppear {
                withAnimation(NMotion.control.animation(reduced: reduceMotion)) { isShown = true }
            }
    }
}
