import NocthlyCore
import SwiftUI

/// Pictures and videos as a mosaic with the first one large, and sounds in rows below.
struct MediaContent: View {
    let items: [WidgetModel.Media]
    let onOpen: (URL) -> Void
    @State private var isExpanded = false

    var body: some View {
        let seen = items.filter { $0.kind != .audio }
        let heard = items.filter { $0.kind == .audio }
        let isLong = seen.count > Mosaic.limit
        let shown = isLong && !isExpanded ? Array(seen.prefix(Mosaic.limit)) : seen
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            if !shown.isEmpty {
                Mosaic(aspect: seen[0].aspect) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { index, item in
                        MediaTile(
                            item: item, rest: isLong && !isExpanded && index == Mosaic.limit - 1 ? seen.count - Mosaic.limit : 0,
                            onExpand: { isExpanded = true }, onOpen: onOpen
                        )
                        .staggeredAppear(index: index < Mosaic.limit ? index : index - Mosaic.limit)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
            }
            if seen.count == 1, let caption = seen[0].caption, !caption.isEmpty {
                Text(caption).nText(.caption, NTheme.textTertiary).lineLimit(2)
            }
            if !heard.isEmpty {
                GrowingList(heard) { item, _, isFollowed in
                    SoundRow(item: item, showsDivider: isFollowed, onOpen: onOpen)
                }
            }
        }
        .nAnimation(.route, value: isExpanded)
    }
}

/// The first picture large, the others around it. More than five go on in rows of four.
nonisolated struct Mosaic: Layout {
    static let limit = 5
    static let gap: CGFloat = 4
    /// Of the first picture when it is the only one.
    var aspect: Double?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 632, height: 0)).width
        let frames = Self.frames(count: subviews.count, width: width, aspect: aspect)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let width = proposal.replacingUnspecifiedDimensions(by: bounds.size).width
        for (subview, frame) in zip(subviews, Self.frames(count: subviews.count, width: width, aspect: aspect)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    static func frames(count: Int, width: CGFloat, aspect: Double? = nil) -> [CGRect] {
        guard count > 0, width > 0 else { return [] }
        if count == 1 {
            let aspect = min(max(aspect ?? 16 / 9, 0.4), 4)
            let height = min(width / aspect, 230)
            return [CGRect(x: 0, y: 0, width: min(height * aspect, width), height: height)]
        }
        let height = min(max(width * 0.32, 110), 204).rounded()
        let half = (height - gap) / 2
        func rest(_ share: CGFloat) -> (x: CGFloat, width: CGFloat) {
            let x = (width * share).rounded() + gap
            return (x, width - x)
        }
        switch count {
        case 2:
            let right = rest(0.5)
            return [CGRect(x: 0, y: 0, width: right.x - gap, height: height), CGRect(x: right.x, y: 0, width: right.width, height: height)]
        case 3:
            let right = rest(0.66)
            return [CGRect(x: 0, y: 0, width: right.x - gap, height: height)]
                + [0, half + gap].map { CGRect(x: right.x, y: $0, width: right.width, height: half) }
        case 4:
            let right = rest(0.56)
            let small = (right.width - gap) / 2
            return [
                CGRect(x: 0, y: 0, width: right.x - gap, height: height), CGRect(x: right.x, y: 0, width: right.width, height: half),
                CGRect(x: right.x, y: half + gap, width: small, height: half),
                CGRect(x: right.x + small + gap, y: half + gap, width: small, height: half),
            ]
        default:
            let right = rest(0.5)
            let small = (right.width - gap) / 2
            let first = [CGRect(x: 0, y: 0, width: right.x - gap, height: height)] + (0..<4).map { index in
                CGRect(
                    x: right.x + CGFloat(index % 2) * (small + gap), y: CGFloat(index / 2) * (half + gap), width: small, height: half
                )
            }
            let side = (width - 3 * gap) / 4
            return first + (0..<(count - limit)).map { index in
                CGRect(
                    x: CGFloat(index % 4) * (side + gap), y: height + gap + CGFloat(index / 4) * (half + gap), width: side, height: half
                )
            }
        }
    }
}

private struct MediaTile: View {
    let item: WidgetModel.Media
    /// How many more there are, on the last one.
    let rest: Int
    let onExpand: @MainActor () -> Void
    let onOpen: (URL) -> Void
    /// Clicked, so that an address that somebody else wrote may be loaded.
    @State private var isAllowed = false

    var body: some View {
        StatefulButton(action: act) {
            // Over a clear view, so a filled picture cannot push the tile wider.
            Color.clear
                .overlay { picture }
                .overlay { mark }
                .clipped()
        } surface: { label, state in
            label
                .overlay(alignment: .bottomLeading) {
                    if state.isHovered, rest == 0, item.state == nil, let caption = item.caption, !caption.isEmpty {
                        words(caption).transition(.opacity)
                    }
                }
                .brightness(state.isPressed ? -0.06 : state.isHovered ? 0.05 : 0)
                .contentShape(Rectangle())
                .focusRing(state.isFocused, in: Rectangle().inset(by: 4))
                .animation(NMotion.hover, value: state)
        }
        // A picture that came inside the result has no page to open.
        .disabled((item.state != nil || item.url.isInlineImage) && rest == 0)
        .nAnimation(.route, value: item.state)
        .accessibilityLabel(spoken)
        .accessibilityHint(hint)
    }

    private var hint: String {
        if rest > 0 || item.url.isInlineImage { return "" }
        return waitsForClick ? L("Carrega a imagem", "Loads the picture") : L("Abre no navegador", "Opens in the browser")
    }

    private var waitsForClick: Bool { pictureNeedsClick && !isAllowed && item.state == nil }
    private var pictureNeedsClick: Bool { item.kind == .image ? item.needsClick : item.posterNeedsClick }

    private func act() {
        if rest > 0 { onExpand() } else if waitsForClick { isAllowed = true } else { onOpen(item.url) }
    }

    @ViewBuilder private var picture: some View {
        if case .making = item.state {
            LinearGradient(
                colors: [NTheme.textPrimary.opacity(0.07), NTheme.textPrimary.opacity(0.2), NTheme.textPrimary.opacity(0.07)],
                startPoint: .leading, endPoint: .trailing
            )
            .nShimmer()
            .transition(.opacity)
        } else if item.state == .failed {
            NTheme.surface
        } else if let url = item.kind == .image ? item.url : item.posterURL {
            AsyncRemoteImage(url: url, maximumSide: 420, needsClick: pictureNeedsClick && !isAllowed) { hasStopped in
                NTheme.surface.overlay {
                    if hasStopped, item.kind == .image {
                        Image(systemName: waitsForClick ? "arrow.down.circle" : "photo")
                            .font(NTheme.Fonts.symbol(18, weight: .light)).foregroundStyle(NTheme.textSecondary)
                    }
                }
            }
            .transition(.opacity)
        } else {
            ground
        }
    }

    /// A video without a still, on its own quiet colour.
    private var ground: some View {
        let color = ServiceStyle.color(for: item.caption ?? item.url.absoluteString)
        return LinearGradient(
            colors: [color.withOpacity(0.5).over(NColorValue(white: 0)).color, color.withOpacity(0.16).over(NColorValue(white: 0)).color],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }

    @ViewBuilder private var mark: some View {
        if rest > 0 {
            NTheme.panel.opacity(0.62).overlay { Text(verbatim: "+\(rest)").nText(.heading, NTheme.textPrimary) }
        } else if case .making(let progress) = item.state {
            Text(progress.map { "\(Int(($0 * 100).rounded()))%" } ?? L("Criando", "Creating"))
                .nText(.label, NTheme.textSecondary)
                .monospacedDigit()
                .contentTransition(.numericText())
                .nAnimation(.control, value: progress)
        } else if item.state == .failed {
            VStack(spacing: 5) {
                Image(systemName: "exclamationmark.circle").font(NTheme.Fonts.symbol(17, weight: .light)).foregroundStyle(NTheme.danger)
                Text(L("Falhou", "Failed")).nText(.caption, NTheme.textSecondary)
            }
        } else if item.kind == .video {
            Image(systemName: "play.fill")
                .font(NTheme.Fonts.symbol(15))
                .foregroundStyle(NTheme.textPrimary)
                .offset(x: 1)
                .frame(width: 40, height: 40)
                .background(NTheme.panel.opacity(0.45), in: Circle())
            if let duration = item.duration {
                Text(WidgetFormat.time(ofSeconds: duration))
                    .nText(.captionStrong, NTheme.textPrimary)
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(NTheme.panel.opacity(0.6), in: Capsule())
                    .padding(NTheme.Space.s)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
    }

    private func words(_ caption: String) -> some View {
        Text(caption)
            .nText(.caption, NTheme.textPrimary)
            .lineLimit(2)
            .padding(NTheme.Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { LinearGradient(colors: [NTheme.panel.opacity(0), NTheme.panel.opacity(0.75)], startPoint: .top, endPoint: .bottom) }
    }

    private var spoken: String {
        if rest > 0 { return L("Mais \(rest)", "\(rest) more") }
        let state: String? = switch item.state {
        case .making(let progress): progress.map { L("criando, \(Int(($0 * 100).rounded()))%", "creating, \(Int(($0 * 100).rounded()))%") } ?? L("criando", "creating")
        case .failed: L("falhou", "failed")
        case nil: item.duration.map(WidgetFormat.time(ofSeconds:))
        }
        return [item.kind == .video ? L("Vídeo", "Video") : L("Imagem", "Image"), item.caption, state].compactMap(\.self).joined(separator: ", ")
    }
}

private struct SoundRow: View {
    let item: WidgetModel.Media
    let showsDivider: Bool
    let onOpen: (URL) -> Void

    var body: some View {
        LinkRow(url: item.state == nil ? item.url : nil, label: spoken, showsDivider: showsDivider, padding: 8, onOpen: onOpen) {
            HStack(spacing: NTheme.Space.m) {
                Image(systemName: "play.fill")
                    .font(NTheme.Fonts.symbol(11))
                    .offset(x: 1)
                    .frame(width: 30, height: 30)
                    .background(NTheme.surfaceActive, in: Circle())
                    .opacity(item.state == nil ? 1 : 0.4)
                Text(item.caption ?? L("Áudio", "Audio")).nText(.body, NTheme.textPrimary).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 0)
                Waveform(levels: Self.ornament(for: item.url), color: NTheme.textTertiary, barWidth: 2, spacing: 2)
                    .frame(height: 20)
                    .nShimmer(item.state != nil)
                if let duration = item.duration {
                    Text(WidgetFormat.time(ofSeconds: duration)).nText(.caption, NTheme.textTertiary).monospacedDigit().fixedSize()
                }
            }
        }
    }

    private var spoken: String {
        [L("Áudio", "Audio"), item.caption, item.duration.map(WidgetFormat.time(ofSeconds:))].compactMap(\.self).joined(separator: ", ")
    }

    /// The look of a sound, not its levels: those are only known after downloading it.
    private static func ornament(for url: URL) -> [Float] {
        var seed = url.absoluteString.utf8.reduce(UInt32(7)) { $0 &* 31 &+ UInt32($1) }
        return (0..<48).map { index in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Float(seed >> 16 & 0xFF) / 255
            return (0.25 + 0.75 * noise) * (0.45 + 0.55 * abs(sin(Float(index) * 0.29)))
        }
    }
}
