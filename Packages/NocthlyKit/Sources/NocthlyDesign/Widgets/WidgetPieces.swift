import NocthlyCore
import SwiftUI

// What the kinds of content share: rows that open something, lists that grow, things that wrap.

/// A row of a list. With an address the whole row opens it, and an arrow comes in under the pointer.
struct LinkRow<Content: View>: View {
    let url: URL?
    /// Everything the row says, for VoiceOver.
    let label: String
    var showsDivider = false
    var alignment: VerticalAlignment = .center
    var padding: CGFloat = 6
    let onOpen: (URL) -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group {
            if let url, LinkPolicy.allows(url) {
                StatefulButton { onOpen(url) } label: {
                    framed
                } surface: { label, state in
                    HStack(alignment: alignment, spacing: 0) {
                        label
                        if state.isHovered || state.isFocused {
                            OpenArrow().padding(.leading, NTheme.Space.s).transition(.opacity.combined(with: .offset(x: -4)))
                        }
                    }
                    .background { shape.fill(NTheme.textPrimary.opacity(state.isPressed ? 0.11 : state.isHovered ? 0.07 : 0)).padding(.horizontal, -NRowMetrics.bleed) }
                    .overlay(alignment: .bottom) { if showsDivider { NDivider().opacity(state.isHovered ? 0 : 1) } }
                    .contentShape(Rectangle())
                    .focusRing(state.isFocused, in: shape)
                    .nAnimation(.press, value: state)
                }
                .accessibilityHint(L("Abre no navegador", "Opens in the browser"))
                .accessibilityLabel(label)
            } else {
                framed
                    .overlay(alignment: .bottom) { if showsDivider { NDivider() } }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(label)
            }
        }
    }

    private var framed: some View {
        content().padding(.vertical, padding).frame(maxWidth: .infinity, minHeight: NTheme.Space.row, alignment: .leading)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }
}

/// The first items of a list. The rest comes in place.
struct GrowingList<Item, Row: View>: View {
    private let items: [Item]
    private let limit: Int
    private let spacing: CGFloat
    /// The item, its position, and whether another one follows.
    private let row: (Item, Int, Bool) -> Row
    @State private var isExpanded = false

    init(_ items: [Item], limit: Int = 5, spacing: CGFloat = 0, @ViewBuilder row: @escaping (Item, Int, Bool) -> Row) {
        self.items = items
        // A button for a single row would take the place of that row.
        self.limit = items.count == limit + 1 ? limit + 1 : limit
        self.spacing = spacing
        self.row = row
    }

    var body: some View {
        let visible = isExpanded ? items : Array(items.prefix(limit))
        VStack(alignment: .leading, spacing: spacing) {
            // By position: ids come from the service and may repeat.
            ForEach(Array(visible.enumerated()), id: \.offset) { index, item in
                row(item, index, index < visible.count - 1)
                    .staggeredAppear(index: index < limit ? index : index - limit)
                    .transition(.opacity)
            }
            if items.count > limit { MoreButton(rest: items.count - limit, isExpanded: $isExpanded).padding(.top, NTheme.Space.xs) }
        }
        .nAnimation(.route, value: isExpanded)
    }
}

/// "Mais 12", and back.
struct MoreButton: View {
    /// How many are left, when they can be counted.
    var rest: Int?
    @Binding var isExpanded: Bool

    var body: some View {
        NButton(title, symbol: isExpanded ? "chevron.up" : "chevron.down", kind: .ghost, size: .small) { isExpanded.toggle() }
            .padding(.leading, -NTheme.Space.s)
    }

    private var title: String {
        if isExpanded { return L("Menos", "Less") }
        return rest.map { L("Mais \($0)", "\($0) more") } ?? L("Ver tudo", "See all")
    }
}

/// Cuts tall content, fading its last lines, and offers the rest.
struct Collapsible<Content: View>: View {
    private let limit: CGFloat
    private let content: Content
    @State private var height: CGFloat = 0
    @State private var isExpanded = false

    init(limit: CGFloat, @ViewBuilder content: () -> Content) {
        self.limit = limit
        self.content = content()
    }

    var body: some View {
        // A few points over the limit are not worth a button.
        let isLong = height > limit + 40
        let isCut = isLong && !isExpanded
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            ClampedHeight(limit: isExpanded ? nil : isLong || height == 0 ? limit : nil) {
                content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .clipped()
            .mask {
                LinearGradient(
                    stops: [.init(color: .black, location: isCut ? 0.7 : 1), .init(color: isCut ? .clear : .black, location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
            }
            if isLong { MoreButton(isExpanded: $isExpanded) }
        }
        .nAnimation(.route, value: isExpanded)
    }
}

/// A person's picture, or their initials on their colour. Square where the service draws people so.
struct PersonMark: View {
    let name: String
    var imageURL: URL?
    var needsClick = false
    var side: CGFloat = 24
    var isSquare = false

    var body: some View {
        Group {
            if let imageURL {
                AsyncRemoteImage(url: imageURL, maximumSide: side, needsClick: needsClick) { _ in initials }
            } else {
                initials
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: isSquare ? side * 0.28 : side / 2, style: .continuous))
        .accessibilityHidden(true)
    }

    private var initials: some View {
        let text = NAvatar.initials(of: name)
        return ServiceStyle.color(for: name).color.overlay {
            Text(text)
                .font(NTypeface.font(side * (text.count > 1 ? 0.38 : 0.46), .semibold))
                .foregroundStyle(NTheme.textOnLight)
        }
    }
}

/// Puts things side by side, and on the next line when there is no more room.
public nonisolated struct Wrap: Layout {
    private let spacing: CGFloat
    private let lineSpacing: CGFloat
    private let isTrailing: Bool

    /// - Parameter isTrailing: the lines end together instead of beginning together.
    public init(spacing: CGFloat = 14, lineSpacing: CGFloat = 8, isTrailing: Bool = false) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing
        self.isTrailing = isTrailing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = Self.frames(of: sizes(of: subviews, width: width), width: width, spacing: spacing, lineSpacing: lineSpacing)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let frames = Self.frames(
            of: sizes(of: subviews, width: bounds.width), width: bounds.width, spacing: spacing, lineSpacing: lineSpacing, isTrailing: isTrailing
        )
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// What is wider than a line takes more height.
    private func sizes(of subviews: Subviews, width: CGFloat) -> [CGSize] {
        subviews.map { subview in
            let size = subview.sizeThatFits(.unspecified)
            return size.width <= width ? size : subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
    }

    /// Things of different heights on one line are centred on it.
    static func frames(of sizes: [CGSize], width: CGFloat, spacing: CGFloat, lineSpacing: CGFloat, isTrailing: Bool = false) -> [CGRect] {
        var frames: [CGRect] = []
        var line: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0
        func close() {
            let height = line.map(\.height).max() ?? 0
            let shift = isTrailing ? width - (line.last?.maxX ?? width) : 0
            frames += line.map { $0.offsetBy(dx: shift, dy: (height - $0.height) / 2) }
            y += height + lineSpacing
            line = []
            x = 0
        }
        for size in sizes {
            let size = CGSize(width: min(size.width, width), height: size.height)
            if x > 0, x + size.width > width + 0.5 { close() }
            line.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
        }
        close()
        return frames
    }
}
