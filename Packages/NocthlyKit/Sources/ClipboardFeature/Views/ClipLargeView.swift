import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One clip with all the room of the panel: the whole text, the whole picture.
struct ClipLargeView: View {
    let tile: ClipPlan.Tile
    let model: ClipboardModel
    let onKey: @MainActor (KeyPress) -> KeyPress.Result
    /// How tall it is without the footer, for a panel that is not taller than it needs.
    let onHeight: @MainActor (CGFloat) -> Void
    let onCopy: @MainActor (_ asPlainText: Bool) -> Void
    @FocusState private var isFocused: Bool

    private var clip: Clip { tile.clip }

    var body: some View {
        VStack(spacing: 0) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat], action: onKey)
        .onAppear { isFocused = true }
    }

    @ViewBuilder private var content: some View {
        switch tile.face.look {
        case .text: LongText(text: clip.text, language: nil, isCode: false, onHeight: onHeight)
        case .code(_, let language): LongText(text: clip.text, language: language, isCode: true, onHeight: onHeight)
        case .link(let link, let title): LinkLook(link: link, title: title, address: clip.text, onHeight: onHeight)
        case .color(let value): ColorLook(value: value, name: clip.text).onAppear { onHeight(0) }
        case .image:
            PictureLook(clip: clip, file: { model.services.clips.imageURL(for: clip.id) }).padding(.horizontal, NTheme.Space.inset)
                .onAppear { onHeight(Self.height(ofPicture: clip)) }
        case .files(let files): FilesLook(files: files, onHeight: onHeight, onReveal: model.reveal)
        }
    }

    /// As tall as it is with the width of the panel, and no larger than its pixels.
    nonisolated static func height(ofPicture clip: Clip) -> CGFloat {
        guard let width = clip.pixelWidth, let height = clip.pixelHeight, width > 0 else { return .infinity }
        return CGFloat(height) * min((NotchLayout.panelWidth - NTheme.Space.inset * 2) / CGFloat(width), 1) + NTheme.Space.s
    }

    static let footer: CGFloat = 60

    // MARK: Where it came from and what to do with it

    private var footer: some View {
        HStack(spacing: NTheme.Space.s) {
            if let source = clip.source { NAppIcon(source.bundleID, name: source.name, size: 18) }
            Text(facts).nText(.caption, NTheme.textSecondary).lineLimit(1)
            Spacer(minLength: NTheme.Space.m)
            if case .link(let link, _) = tile.face.look, link.isWeb {
                NButton(L("Abrir", "Open"), symbol: "arrow.up.right") { model.openLink(link) }
            }
            NButton(isCopied ? L("Copiado", "Copied") : L("Copiar", "Copy"), symbol: isCopied ? "checkmark" : "doc.on.doc", kind: .primary) { onCopy(false) }
        }
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.top, NTheme.Space.m)
        .frame(height: Self.footer, alignment: .top)
        .nAnimation(.control, value: isCopied)
    }

    private var isCopied: Bool { model.sign?.id == clip.id }

    private var facts: String {
        let size: String? = switch tile.face.look {
        case .image: [ClipWords.size(of: clip), ClipWords.bytes(clip.byteCount)].compactMap(\.self).joined(separator: "  ·  ")
        case .text, .code: ClipWords.length(of: clip.text)
        default: nil
        }
        let day = ClipWords.heading(.day(model.calendar.startOfDay(for: clip.copiedAt)), now: model.now(), calendar: model.calendar)
        return [clip.source?.name, "\(day) \(ClipWords.time(clip.copiedAt))", size].compactMap(\.self).joined(separator: "  ·  ")
    }
}

/// A text to read and to take a part of.
private struct LongText: View {
    let text: String
    let language: String?
    let isCode: Bool
    let onHeight: @MainActor (CGFloat) -> Void

    /// Longer than this, the layout of one text would stop the panel.
    private static let limit = 20_000

    var body: some View {
        let start = text.prefix(Self.limit), isCut = start.endIndex < text.endIndex
        NScroll {
            VStack(alignment: .leading, spacing: NTheme.Space.m) {
                Group {
                    if isCode {
                        CodeText(text: String(start), language: language, size: 12).lineSpacing(3)
                    } else {
                        Text(String(start)).nText(.reading, NTheme.textPrimary).lineSpacing(3)
                    }
                }
                .textSelection(.enabled)
                .suppressesSystemMenu()
                if isCut { Text(L("O resto vai junto quando você copia", "The rest comes along when you copy")).nText(.caption, NTheme.textSecondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, NTheme.Space.inset)
            .padding(.vertical, NTheme.Space.m)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
        }
    }
}

private struct PictureLook: View {
    let clip: Clip
    let file: () -> URL?
    @State private var image: CGImage?
    @State private var isMissing = false

    /// Pixels: enough for the whole panel on a Retina screen.
    private static let side = 1_600

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fit)
                    // Before the frame, which is larger than the picture on two of its sides.
                    .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
                    // A small picture is not blown up beyond what it has.
                    .frame(maxWidth: CGFloat(clip.pixelWidth ?? image.width), maxHeight: CGFloat(clip.pixelHeight ?? image.height))
                    .transition(.opacity)
            } else if isMissing {
                NEmptyState(L("Esta imagem não abriu", "This image could not be opened"), symbol: "photo")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, NTheme.Space.s)
        .accessibilityElement()
        .accessibilityLabel([L("Imagem", "Image"), ClipWords.size(of: clip)].compactMap(\.self).joined(separator: ", "))
        .task(id: clip.id) {
            guard let url = file(), let image = await ClipPictures.read(url, side: Self.side) else { return isMissing = true }
            guard !Task.isCancelled else { return }
            withAnimation(NMotion.fade) { self.image = image }
        }
    }
}

private struct ColorLook: View {
    let value: NColorValue
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            Text(name).font(NTypeface.mono(26, .medium)).foregroundStyle(value.ink)
            ForEach(value.names, id: \.self) { Text($0).font(NTypeface.mono(12)).foregroundStyle(value.ink.opacity(0.66)) }
        }
        .textSelection(.enabled)
        .suppressesSystemMenu()
        .padding(NTheme.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background(value.color, in: RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous).strokeBorder(NTheme.line, lineWidth: NTheme.hairline) }
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.top, NTheme.Space.s)
    }
}

extension NColorValue {
    /// The same colour in the other two ways that people write one.
    nonisolated var names: [String] {
        let channels = [red, green, blue].map { Int(($0 * 255).rounded()) }
        let high = max(red, green, blue), low = min(red, green, blue), range = high - low, light = (high + low) / 2
        let saturation = range == 0 ? 0 : range / (1 - abs(2 * light - 1))
        var hue: Double = 0
        if range > 0 {
            hue = high == red ? (green - blue) / range : high == green ? (blue - red) / range + 2 : (red - green) / range + 4
            hue = (hue < 0 ? hue + 6 : hue) * 60
        }
        return [
            "rgb(\(channels.map(String.init).joined(separator: ", ")))",
            "hsl(\(Int(hue.rounded()) % 360), \(Int((saturation * 100).rounded()))%, \(Int((light * 100).rounded()))%)",
        ]
    }
}

private struct LinkLook: View {
    let link: ClipLink
    let title: String
    let address: String
    let onHeight: @MainActor (CGFloat) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            LinkMark(link: link, size: 34)
            Text(title).nText(.display, NTheme.textPrimary).lineLimit(3)
            Text(address).font(NTypeface.mono(12)).foregroundStyle(NTheme.textSecondary).lineLimit(6).lineSpacing(3)
        }
        .textSelection(.enabled)
        .suppressesSystemMenu()
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.vertical, NTheme.Space.m)
        // Measured as it wants to be, and not as it was squeezed into the panel of before.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct FilesLook: View {
    let files: [URL]
    let onHeight: @MainActor (CGFloat) -> Void
    let onReveal: @MainActor (URL) -> Void

    var body: some View {
        NScroll {
            LazyVStack(spacing: 0) {
                ForEach(Array(files.enumerated()), id: \.offset) { _, file in FileRow(file: file) { onReveal(file) } }
            }
            .padding(.horizontal, NTheme.Space.inset)
            .padding(.vertical, NTheme.Space.s)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
        }
    }
}

/// A file and where it is. One that was moved or deleted says so, and there is nothing to show in the Finder.
private struct FileRow: View {
    let file: URL
    let onReveal: @MainActor () -> Void
    @State private var look: FileLook?
    @Environment(\.fileLooks) private var given

    private var looks: FileLooks { given ?? .shared }

    var body: some View {
        let isMissing = (look ?? looks.known(file))?.isMissing == true, place = ClipWords.place(of: file)
        NRow(
            file.lastPathComponent, subtitle: isMissing ? L("Não está mais em \(place)", "No longer in \(place)") : place,
            action: isMissing ? nil : onReveal
        ) {
            FileIcon(url: file, size: 28)
        } trailing: {
            if !isMissing { Image(systemName: "folder").font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textTertiary) }
        }
        .accessibilityHint(isMissing ? "" : L("Mostra no Finder", "Shows it in the Finder"))
        .task(id: file) { look = await looks.look(at: file) }
    }
}
