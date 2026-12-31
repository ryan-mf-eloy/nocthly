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
        /// The same, and over that view when neither side of it has room for all of the content.
        case over(PanelAttachment)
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
    /// What opens upwards ends below the header, whose middle is behind the camera housing.
    static let top: CGFloat = 40

    /// Room available on the better side of the anchor.
    static func maximumHeight(anchor: CGRect, container: CGSize, coversAnchor: Bool = false) -> CGFloat {
        coversAnchor ? container.height - top - margin : max(below(anchor, in: container), above(anchor))
    }

    private static func below(_ anchor: CGRect, in container: CGSize) -> CGFloat { container.height - anchor.maxY - gap - margin }
    private static func above(_ anchor: CGRect) -> CGFloat { anchor.minY - gap - top }

    static func origin(anchor: CGRect, size: CGSize, container: CGSize, attachment: PanelAttachment, coversAnchor: Bool = false) -> CGPoint {
        let x = switch attachment {
        case .leading: anchor.minX
        case .center: anchor.midX - size.width / 2
        case .trailing: anchor.maxX - size.width
        }
        let room = below(anchor, in: container)
        let y = if coversAnchor, size.height > max(room, above(anchor)) {
            container.height - margin - size.height
        } else {
            size.height <= room || room >= above(anchor) ? anchor.maxY + gap : anchor.minY - gap - size.height
        }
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
                    // Always there, so what leaves can fade. Empty, it takes no clicks.
                    GeometryReader { proxy in
                        ZStack {
                            ForEach(overlays) { overlay in
                                PanelOverlayView(overlay: overlay, anchor: proxy[overlay.anchor]).transition(.floating)
                            }
                        }
                        .nAnimation(.control, value: overlays.map(\.id))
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
            // A click on what floats is not a click on the field below it.
            case .attached(let attachment):
                AttachedLayout(anchor: anchor, attachment: attachment) { overlay.content.keyboardZone(false) }
            case .over(let attachment):
                AttachedLayout(anchor: anchor, attachment: attachment, coversAnchor: true) { overlay.content.keyboardZone(false) }
            case .modal:
                overlay.content.keyboardZone(false).padding(NTheme.Space.l)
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
    var coversAnchor = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for subview in subviews {
            let offer = ProposedViewSize(
                width: max(bounds.width - 2 * PanelPlacement.margin, 0),
                height: max(PanelPlacement.maximumHeight(anchor: anchor, container: bounds.size, coversAnchor: coversAnchor), 0)
            )
            let size = subview.sizeThatFits(offer)
            let origin = PanelPlacement.origin(
                anchor: anchor, size: size, container: bounds.size, attachment: attachment, coversAnchor: coversAnchor
            )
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
                    switch placement {
                    case .attached, .over:
                        overlay().fixedSize().alignmentGuide(.top) { $0[.top] - PanelPlacement.gap }
                            .frame(height: 0, alignment: .top)
                    case .modal, .bottom:
                        overlay().padding(NTheme.Space.m)
                    }
                }
            }
            .zIndex(isPresented && !hasHost ? 1 : 0)
    }

    private var fallbackAlignment: Alignment {
        switch placement {
        case .attached(.leading), .over(.leading): .bottomLeading
        case .attached(.center), .over(.center), .bottom: .bottom
        case .attached(.trailing), .over(.trailing): .bottomTrailing
        case .modal: .center
        }
    }
}

extension View {
    /// Any content in the panel's top layer, next to this view, until a click outside or Esc.
    ///
    /// It never opens a window, unlike `.popover`, so it stays hidden from screen sharing.
    /// - Parameter coversAnchor: goes over this view rather than show less, when neither side has room for all of it.
    public func nPopover(
        isPresented: Binding<Bool>, alignment: NMenuAlignment = .leading, coversAnchor: Bool = false, @ViewBuilder content: @escaping () -> some View
    ) -> some View {
        panelOverlay(
            isPresented: isPresented.wrappedValue,
            placement: coversAnchor ? .over(alignment.attachment) : .attached(alignment.attachment),
            onOutsideClick: { isPresented.wrappedValue = false }
        ) {
            PopoverSurface(content: content()) { isPresented.wrappedValue = false }
        }
    }

    /// The surface of everything that floats: opaque, with a hairline border.
    public func floatingSurface(cornerRadius: CGFloat = NTheme.Radius.popover) -> some View {
        modifier(FloatingSurface(cornerRadius: cornerRadius))
    }
}

private struct PopoverSurface<Content: View>: View {
    @FocusState private var isFocused: Bool
    let content: Content
    let onClose: @MainActor () -> Void

    var body: some View {
        content
            .floatingSurface()
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(.escape) {
                onClose()
                return .handled
            }
            .onExitCommand { onClose() }
            .task { isFocused = true }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { onClose() }
    }
}

private struct FloatingSurface: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(NTheme.surfaceRaised, in: shape)
            .overlay { shape.strokeBorder(NTheme.line, lineWidth: NTheme.hairline) }
            .clipShape(shape)
    }
}

private struct FloatingPresence: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    let isIn: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isIn ? 1 : 0)
            .scaleEffect(isIn || reduceMotion ? 1 : 0.97)
            .blur(radius: isIn || reduceMotion ? 0 : 4)
    }
}

extension AnyTransition {
    /// How what floats comes and goes.
    public static var floating: AnyTransition {
        .modifier(active: FloatingPresence(isIn: false), identity: FloatingPresence(isIn: true))
    }
}
