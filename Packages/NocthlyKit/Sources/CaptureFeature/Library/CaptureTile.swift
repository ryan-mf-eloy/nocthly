import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One picture of the mosaic. A click opens it, a drag takes the file elsewhere, and the rest comes up with the pointer.
struct CaptureTile: View {
    let item: CaptureItem
    let size: CGSize
    let model: CaptureHistoryModel
    /// The keyboard is here.
    let isCurrent: Bool
    let onOpen: @MainActor () -> Void
    let onOpenWindow: (@MainActor () -> Void)?
    @State private var image: CGImage?
    @State private var isMissing = false
    @State private var isHovered = false
    @State private var isMenuOpen = false
    /// Where the words searched for are, from 0 to 1.
    @State private var places: [CGRect] = []
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    /// Pixels: sharp on a Retina display.
    static let side: CGFloat = 640

    private struct Version: Hashable {
        var item: CaptureItem
        var revision: Int
    }

    private struct Search: Hashable {
        var query: String
        var version: Version
    }

    var body: some View {
        described(
            tile
                // Not a `Button`: it would keep the press to itself and the drag would never start.
                .onTapGesture(perform: tap)
                .onDrag { CaptureStore.exists(item.fileURL) ? NSItemProvider(object: item.fileURL as NSURL) : NSItemProvider() }
                .overlay(alignment: .bottom) { actions }
                .overlay(alignment: .topLeading) { choice }
                .onHover { isHovered = $0 }
                .scaleEffect(isActive && !reduceMotion ? 1.018 : 1)
                .shadow(color: .black.opacity(isActive ? 0.6 : 0), radius: 12, y: 6)
                .zIndex(isActive ? 1 : 0)
                .nAnimation(.press, value: isActive)
                .nAnimation(.control, value: isPicked)
                .nAnimation(.control, value: model.isPicking)
        )
        .task(id: version) { await load() }
        .task(id: Search(query: model.query, version: version)) { await findWords() }
    }

    private var version: Version { Version(item: item, revision: model.revision) }

    private var tile: some View {
        // An overlay takes no part in the layout: a picture cut at the sides would push its neighbours.
        Color.clear
            .frame(width: size.width, height: size.height)
            .overlay { picture }
            .overlay { FoundWords(places: places, picture: pictureSize) }
            .background(NTheme.surface)
            .overlay(alignment: .bottomLeading) { duration }
            .overlay(alignment: .topTrailing) { unsaved }
            .clipShape(shape)
            .overlay { edge }
            .contentShape(shape)
    }

    /// The dark line inside the white one keeps it visible on a white picture.
    @ViewBuilder private var edge: some View {
        if isCurrent || isPicked {
            shape.inset(by: 2).strokeBorder(.black.opacity(0.7), lineWidth: 2)
            shape.strokeBorder(NTheme.textPrimary, lineWidth: 2)
        } else {
            shape.strokeBorder(NTheme.line, lineWidth: NTheme.hairline)
        }
    }

    @ViewBuilder private var picture: some View {
        if let image = image ?? model.thumbnails.ready(item, side: Self.side) {
            Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
        } else if isMissing {
            Image(systemName: item.kind == .screenshot ? "photo.badge.exclamationmark" : "video.slash")
                .font(NTheme.Fonts.symbol(20, weight: .light)).foregroundStyle(NTheme.textTertiary)
        }
    }

    private var pictureSize: CGSize { CGSize(width: max(1, item.pixelWidth), height: max(1, item.pixelHeight)) }

    @ViewBuilder private var duration: some View {
        if item.kind == .recording {
            VideoLength(seconds: item.duration)
                .opacity(isActive ? 0 : 1)
        }
    }

    @ViewBuilder private var unsaved: some View {
        if model.drafts.contains(item.id) {
            Circle().fill(NTheme.accent).frame(width: 7, height: 7)
                .padding(2).background(NTheme.scrim, in: Circle())
                .padding(7)
        }
    }

    // MARK: Under the pointer

    /// Kept in place while hidden, so that the menu it opened does not lose its anchor.
    private var actions: some View {
        HStack(spacing: 0) {
            // A narrow picture has room for the buttons only.
            ViewThatFits(in: .horizontal) {
                Text(moment).font(NTheme.Fonts.number(11)).foregroundStyle(NTheme.textPrimary).lineLimit(1).fixedSize()
                Color.clear.frame(width: 0, height: 1)
            }
            .padding(.leading, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            NIconButton("doc.on.doc", label: L("Copiar", "Copy")) { Task { await model.copy(item) } }
            NMenu(items, label: L("Mais opções", "More options"), width: 220, alignment: .trailing) { isOpen in
                MenuTriggerDots(isOpen: isOpen).onChange(of: isOpen) { _, isOpen in isMenuOpen = isOpen }
            }
        }
        .padding(.trailing, 4)
        .padding(.bottom, 4)
        .padding(.top, 20)
        .background {
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.62), .black.opacity(0.86)], startPoint: .top, endPoint: .bottom)
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: NTheme.Radius.control, bottomTrailingRadius: NTheme.Radius.control, style: .continuous))
                .allowsHitTesting(false)
        }
        .opacity(isActive ? 1 : 0)
        .allowsHitTesting(isActive)
        .accessibilityHidden(true)
    }

    private var moment: String {
        [CaptureText.time(item.createdAt), item.duration.map(CaptureText.duration)].compactMap(\.self).joined(separator: "  ")
    }

    /// A ring to choose several without the keyboard.
    private var choice: some View {
        Button { model.pick(item.id) } label: {
            ZStack {
                Circle().fill(isPicked ? NTheme.textPrimary : NTheme.scrim)
                Circle().strokeBorder(NTheme.textPrimary.opacity(isPicked ? 1 : 0.8), lineWidth: 1.2)
                if isPicked { NCheckmark(size: 9, color: NTheme.textOnLight) }
            }
            .frame(width: 18, height: 18)
            .background { Circle().inset(by: -2).fill(.black.opacity(isPicked ? 0.7 : 0)) }
            .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(FadingPress())
        .padding(2)
        .opacity(isActive || model.isPicking ? 1 : 0)
        .allowsHitTesting(isActive || model.isPicking)
        .accessibilityHidden(true)
    }

    private var items: [NMenuItem] {
        var items: [NMenuItem] = []
        if let onOpenWindow { items.append(NMenuItem(L("Abrir em uma janela", "Open in a window"), symbol: "macwindow", action: onOpenWindow)) }
        return items + [
            NMenuItem(L("Mostrar no Finder", "Show in Finder"), symbol: "folder") { model.reveal(item) },
            .separator,
            NMenuItem(L("Tirar da lista", "Remove from the list"), symbol: "minus.circle") { Task { await model.remove(item) } },
            NMenuItem(L("Apagar arquivo", "Delete file"), symbol: "trash", isDestructive: true) { model.deleting = [item] },
        ]
    }

    private var isPicked: Bool { model.picked.contains(item.id) }
    private var isActive: Bool { (isHovered && !model.isPicking) || isMenuOpen }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

    private func tap() {
        let keys = NSEvent.modifierFlags
        if keys.contains(.shift) {
            model.pick(through: item.id)
        } else if keys.contains(.command) || model.isPicking {
            model.pick(item.id)
        } else {
            onOpen()
        }
    }

    // MARK: Loading

    private func load() async {
        let image = await model.thumbnails.image(for: item, side: Self.side)
        guard !Task.isCancelled, image !== self.image || isMissing != (image == nil) else { return }
        withAnimation(NMotion.fade) {
            self.image = image
            isMissing = image == nil
        }
    }

    private func findWords() async {
        guard model.isSearching else {
            if !places.isEmpty { withAnimation(NMotion.fade) { places = [] } }
            return
        }
        // Whoever types goes on typing.
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        let found = await model.words.places(of: model.query, in: item)
        guard !Task.isCancelled, found != places else { return }
        withAnimation(NMotion.fade) { places = found }
    }

    // MARK: VoiceOver

    private func described(_ content: some View) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CaptureText.description(item) + (model.drafts.contains(item.id) ? L(", não salva", ", not saved") : ""))
            .accessibilityHint(hint)
            .accessibilityAddTraits(isPicked || isCurrent ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onOpen() }
            .accessibilityAction(named: L("Copiar", "Copy")) { Task { await model.copy(item) } }
            .accessibilityAction(named: isPicked ? L("Tirar da seleção", "Deselect") : L("Selecionar", "Select")) { model.pick(item.id) }
            .accessibilityAction(named: L("Mostrar no Finder", "Show in Finder")) { model.reveal(item) }
            .accessibilityAction(named: L("Tirar da lista", "Remove from the list")) { Task { await model.remove(item) } }
            .accessibilityAction(named: L("Apagar arquivo", "Delete file")) { model.deleting = [item] }
    }

    private var hint: String {
        isMissing ? L("O arquivo não está mais na pasta", "The file is no longer in its folder") : L("Abre a captura", "Opens the capture")
    }
}

/// Dims a picture except where the words searched for are.
private struct FoundWords: View {
    let places: [CGRect]
    /// The picture fills the tile, so part of it may be outside.
    let picture: CGSize

    var body: some View {
        if !places.isEmpty {
            GeometryReader { geometry in
                let boxes = places.map { Self.box($0, of: picture, filling: geometry.size) }
                ZStack(alignment: .topLeading) {
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: geometry.size))
                        for box in boxes { path.addRoundedRect(in: box, cornerSize: CGSize(width: 3, height: 3)) }
                    }
                    .fill(.black.opacity(0.58), style: FillStyle(eoFill: true))
                    ForEach(Array(boxes.enumerated()), id: \.offset) { _, box in
                        RoundedRectangle(cornerRadius: 3).stroke(NTheme.textPrimary, lineWidth: 1.5)
                            .frame(width: box.width, height: box.height)
                            .offset(x: box.minX, y: box.minY)
                    }
                }
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    /// With some air, and never too small to be seen.
    static func box(_ place: CGRect, of picture: CGSize, filling size: CGSize) -> CGRect {
        let scale = max(size.width / picture.width, size.height / picture.height)
        let shown = CGSize(width: picture.width * scale, height: picture.height * scale)
        let box = CGRect(
            x: place.minX * shown.width - (shown.width - size.width) / 2, y: place.minY * shown.height - (shown.height - size.height) / 2,
            width: place.width * shown.width, height: place.height * shown.height
        )
        return box.insetBy(dx: min(-2, (box.width - 14) / 2), dy: min(-2, (box.height - 9) / 2))
    }
}
