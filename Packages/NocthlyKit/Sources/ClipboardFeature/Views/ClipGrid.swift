import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Everything that was copied, one row after another. Only what is on screen exists, so thousands scroll like ten.
struct ClipGrid: View {
    let model: ClipboardModel
    let hasSelection: Bool
    let onCopy: @MainActor (Clip, _ asPlainText: Bool) -> Void
    @State private var band = Band()
    @State private var position = ScrollPosition(edge: .top)
    /// Read when the selection moves, never drawn, so scrolling makes nothing again.
    @State private var viewport = Viewport()
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    /// The part that exists: what is on screen and some more, in steps, so that a small movement changes nothing.
    struct Band: Hashable {
        static let step: CGFloat = 240
        var top: CGFloat = -Band.step
        var bottom: CGFloat = 720

        init() {}

        init(offset: CGFloat, height: CGFloat) {
            top = (max(offset, 0) / Self.step).rounded(.down) * Self.step - Self.step
            bottom = top + ((height / Self.step).rounded(.up) + 3) * Self.step
        }
    }

    private final class Viewport {
        var offset: CGFloat = 0
        var height: CGFloat = 0
    }

    private struct Sight: Hashable {
        var offset: CGFloat
        var height: CGFloat
    }

    var body: some View {
        let plan = model.plan, words = model.words
        NScroll(position: $position) {
            PlacedLayout(size: CGSize(width: ClipPlan.width, height: plan.height)) {
                ForEach(plan.headings(from: band.top, to: band.bottom)) { heading in
                    Text(ClipWords.heading(heading.id, now: model.now(), calendar: model.calendar))
                        .nText(.caption, NTheme.textSecondary)
                        .frame(width: heading.frame.width, height: heading.frame.height, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                        .layoutValue(key: PlacedLayout.Place.self, value: heading.frame)
                        .transition(.opacity)
                }
                ForEach(plan.tiles(from: band.top, to: band.bottom)) { tile in
                    ClipTile(tile: tile, model: model, words: words, isCurrent: hasSelection && model.selectedID == tile.id) { onCopy(tile.clip, $0) }
                        .layoutValue(key: PlacedLayout.Place.self, value: tile.frame)
                        .zIndex(model.hoveredID == tile.id || model.sign?.id == tile.id ? 1 : 0)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
            .nAnimation(.page, value: model.arrangement)
            .padding(.horizontal, NTheme.Space.inset)
            .padding(.bottom, NTheme.Space.xl)
            .frame(maxWidth: .infinity)
        }
        .onScrollGeometryChange(for: Sight.self) { geometry in
            Sight(offset: geometry.contentOffset.y + geometry.contentInsets.top, height: geometry.containerSize.height)
        } action: { _, sight in
            viewport.offset = sight.offset
            viewport.height = sight.height
            let new = Band(offset: sight.offset, height: sight.height)
            if new != band { band = new }
        }
        .onChange(of: band, initial: true) { more() }
        .onChange(of: model.arrangement) { more() }
        .onChange(of: model.request.query) { position.scrollTo(y: 0) }
        .onChange(of: model.selectedID) { _, id in if hasSelection { reveal(id) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Copiados", "Clipboard"))
    }

    private func more() { if band.bottom >= model.plan.height { model.loadMore() } }

    /// Brings the selection into sight, with what is above it when it is in the first row of a day.
    private func reveal(_ id: UUID?) {
        guard let tile = model.plan[id], viewport.height > 0 else { return }
        let top = tile.frame.minY - ClipPlan.headingHeight - NTheme.Space.l, bottom = tile.frame.maxY + NTheme.Space.xl
        let target: CGFloat
        if top < viewport.offset { target = max(top, 0) } else if bottom > viewport.offset + viewport.height { target = bottom - viewport.height } else { return }
        withAnimation(NMotion.control.animation(reduced: reduceMotion)) { position.scrollTo(y: target) }
    }
}

/// Puts each view where it says it goes.
private nonisolated struct PlacedLayout: Layout {
    struct Place: LayoutValueKey {
        static let defaultValue = CGRect.zero
    }

    let size: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let place = view[Place.self]
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), anchor: .topLeading, proposal: ProposedViewSize(place.size))
        }
    }
}
