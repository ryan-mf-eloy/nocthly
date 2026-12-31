import CoreGraphics
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The mark of a known service, or the initial of the site. It never comes from the network.
struct LinkMark: View {
    let link: ClipLink
    let size: CGFloat

    var body: some View {
        Group {
            if let service = link.service { ServiceIcon(id: service, name: link.host, size: size) } else { NAvatar(name: link.site, side: size) }
        }
        .accessibilityHidden(true)
    }
}

/// A link in the grid: where it goes and what the page is called, with its picture from top to bottom on the right.
///
/// The tile has the same size with and without what the site says, so nothing around it moves when that arrives.
struct LinkFace: View {
    let clip: Clip
    let link: ClipLink
    /// What the app that copied it said, or the address.
    let title: String
    let preview: LinkPreview?
    let pictures: ClipPictures
    let size: CGSize
    /// The buttons are over the picture.
    let isActive: Bool
    let found: (_ text: String, _ style: NTextStyle) -> AttributedString
    let ink: Color
    @State private var site: ClipPictures.Site?
    @State private var isMissing = false

    /// Pixels: enough for the widest tile on a Retina screen.
    static let side = 480

    static func width(ofPictureIn width: CGFloat) -> CGFloat { (width * 0.4).rounded() }

    var body: some View {
        let pictureWidth = preview?.imageURL == nil || isMissing ? 0 : Self.width(ofPictureIn: size.width)
        // What was known and what the site says take each other's place, whole.
        ZStack(alignment: .topLeading) { words.padding(.trailing, pictureWidth).id(preview).transition(.opacity) }
            .padding(.horizontal, 11).padding(.top, 10)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .overlay(alignment: .trailing) {
                if pictureWidth > 0, let site = site ?? pictures.readySite(of: clip.id, side: Self.side) {
                    LinkPicture(site: site)
                        .frame(width: pictureWidth, height: size.height)
                        .clipped()
                        .mask { LinearGradient(colors: [.black, .black, .black.opacity(isActive ? 0.1 : 1)], startPoint: .top, endPoint: .bottom) }
                        .transition(.opacity)
                }
            }
            .task(id: preview?.imageURL) {
                guard let url = preview?.imageURL else { return }
                let site = await pictures.site(of: clip.id, side: Self.side, url: url)
                guard !Task.isCancelled else { return }
                withAnimation(NMotion.fade) {
                    self.site = site
                    isMissing = site == nil
                }
            }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                LinkMark(link: link, size: 15)
                Text(found(link.host, .caption)).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
            }
            ViewThatFits(in: .horizontal) {
                if let summary = preview?.summary {
                    VStack(alignment: .leading, spacing: 2) {
                        name.lineLimit(1)
                        // As long as it is, it does not decide whether the name fits in one line.
                        Text(summary).nText(.caption, NTheme.textSecondary).lineLimit(1).frame(idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                    }
                }
                name.lineLimit(2)
            }
        }
    }

    private var name: some View { Text(found(preview?.title ?? title, .label)).nText(.label, ink) }
}

/// The picture of a site, in the way that suits it.
private struct LinkPicture: View {
    let site: ClipPictures.Site

    var body: some View {
        switch site.cover {
        case .photo:
            // The faces of a tall one are at its top. An overlay takes no part in the layout.
            Color.clear.overlay(alignment: site.image.height > site.image.width ? .top : .center) { picture.aspectRatio(contentMode: .fill) }
        case .card(let ground): ground.color.overlay { SiteImage(site: site, radius: 0) }
        case .mark, .small:
            SiteImage(site: site, radius: NTheme.Radius.small).padding(.horizontal, 14).padding(.vertical, 18).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var picture: Image { Image(decorative: site.image, scale: 2).resizable() }
}

/// All of a picture, in its own proportions.
private struct SiteImage: View {
    let site: ClipPictures.Site
    let radius: CGFloat
    /// Where it stays in room of other proportions.
    var alignment: Alignment = .center

    var body: some View {
        let image = Image(decorative: site.image, scale: 2).resizable().aspectRatio(contentMode: .fit)
        Group {
            // The corners of a mark may have something in them.
            switch site.cover {
            case .mark(isDark: true): image.colorInvert().hueRotation(.degrees(180))
            case .mark: image
            case .photo, .card, .small: image.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        }
        // A small one is not blown up beyond what it has.
        .frame(maxWidth: CGFloat(site.image.width), maxHeight: CGFloat(site.image.height), alignment: alignment)
    }
}

/// Asks the site of a link that stays on screen for how it looks. One that only passes by is not worth a visit.
struct SiteVisit: View {
    let clip: Clip
    let model: ClipboardModel
    @State private var isOnScreen = false

    private static let stay: Duration = .milliseconds(700)

    var body: some View {
        // The grid is still there behind a clip seen large, but nobody sees it.
        let isSeen = isOnScreen && model.open == nil
        Color.clear
            .onScrollVisibilityChange(threshold: 0.6) { isOnScreen = $0 }
            .task(id: isSeen) {
                guard isSeen, model.previews[clip.id] == nil, (try? await Task.sleep(for: Self.stay)) != nil,
                      let preview = await model.visit(clip, side: LinkFace.side)
                else { return }
                withAnimation(NMotion.fade) { model.keep(preview, of: clip) }
            }
    }
}

/// A link with all the room of the panel. What the site says takes its place beside the words, which stay where they are.
struct LinkLook: View {
    let clip: Clip
    let link: ClipLink
    let title: String
    let model: ClipboardModel
    let onHeight: @MainActor (CGFloat) -> Void
    @State private var site: ClipPictures.Site?
    /// Taking long enough to wonder.
    @State private var isWaiting = false
    /// Decided once: when the site turns out to have no picture, the words stay where they are.
    @State private var hasSide: Bool

    /// As tall as what most sites say, so that the panel stays as it is when that arrives.
    private static let picture = CGSize(width: 256, height: 186)
    /// As tall as most of them are at that width.
    private static let waiting: CGFloat = 134
    private static let mark = CGSize(width: 208, height: 104)
    /// Pixels: all that is kept.
    private static let side = 800

    private var preview: LinkPreview? { model.previews[clip.id] }

    init(clip: Clip, link: ClipLink, title: String, model: ClipboardModel, onHeight: @escaping @MainActor (CGFloat) -> Void) {
        self.clip = clip
        self.link = link
        self.title = title
        self.model = model
        self.onHeight = onHeight
        _hasSide = State(initialValue: model.mayHavePicture(clip))
    }

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.xxl) {
            ZStack(alignment: .topLeading) { words.id(preview).transition(.opacity) }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            if link.isWeb, hasSide {
                side.frame(width: Self.picture.width, height: Self.picture.height, alignment: .topTrailing)
            }
        }
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.vertical, NTheme.Space.m)
        // Measured as it wants to be, and not as it was squeezed into the panel of before.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { await find() }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            HStack(spacing: 7) {
                LinkMark(link: link, size: 18)
                Text(link.host).nText(.label, NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
            }
            Text(preview?.title ?? title).nText(.display, NTheme.textPrimary).lineLimit(3)
            if let summary = preview?.summary { Text(summary).nText(.reading, NTheme.textSecondary).lineSpacing(2).lineLimit(3) }
            Text(clip.text).font(NTypeface.mono(11.5)).foregroundStyle(NTheme.textSecondary).lineSpacing(2)
                .lineLimit(preview?.summary == nil ? 4 : 2).truncationMode(.middle)
                .padding(.top, 2)
        }
        .textSelection(.enabled)
        .suppressesSystemMenu()
    }

    @ViewBuilder private var side: some View {
        if let site = site ?? pictures.readySite(of: clip.id, side: Self.side) ?? pictures.readySite(of: clip.id, side: LinkFace.side) {
            SiteImage(site: site, radius: NTheme.Radius.card, alignment: .topTrailing)
                // A mark is not a picture: it stays smaller.
                .frame(maxWidth: site.cover.hasAir ? Self.mark.width : nil, maxHeight: site.cover.hasAir ? Self.mark.height : nil, alignment: .topTrailing)
                .transition(.opacity)
        } else if isWaiting {
            RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous).fill(NTheme.textPrimary.opacity(0.07))
                .frame(height: Self.waiting)
                .nShimmer()
                .transition(.opacity)
                .accessibilityElement()
                .accessibilityLabel(L("Carregando", "Loading"))
        }
    }

    private var pictures: ClipPictures { model.pictures }

    private func find() async {
        let late = Task {
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil, !Task.isCancelled else { return }
            withAnimation(NMotion.fade) { isWaiting = true }
        }
        defer { late.cancel() }
        let known = preview
        var preview = known
        if known == nil { preview = await model.visit(clip, side: Self.side) }
        var site: ClipPictures.Site?
        if let url = preview?.imageURL { site = await pictures.site(of: clip.id, side: Self.side, url: url) }
        guard !Task.isCancelled else { return }
        withAnimation(NMotion.fade) {
            if known == nil, let preview { model.keep(preview, of: clip) }
            self.site = site
            isWaiting = false
        }
    }
}
