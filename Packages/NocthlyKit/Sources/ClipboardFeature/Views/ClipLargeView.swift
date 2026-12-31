import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One clip with all the room of the panel: the whole text, the whole picture.
struct ClipLargeView: View {
    let tile: ClipPlan.Tile
    let model: ClipboardModel
    let onKey: @MainActor (KeyPress) -> KeyPress.Result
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
        case .text: LongText(text: clip.text, language: nil, isCode: false)
        case .code(_, let language): LongText(text: clip.text, language: language, isCode: true)
        case .link(let link, let title): LinkLook(link: link, title: title, address: clip.text)
        case .color(let value): ColorLook(value: value, name: clip.text)
        case .image: PictureLook(clip: clip, file: { model.services.clips.imageURL(for: clip.id) }).padding(.horizontal, NTheme.Space.inset)
        case .files(let files): FilesLook(files: files, onReveal: model.reveal)
        }
    }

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
        .padding(.bottom, NTheme.Space.l)
        .nAnimation(.control, value: isCopied)
    }

    private var isCopied: Bool { model.sign?.id == clip.id }

    private var facts: String {
        let size: String? = switch tile.face.look {
        case .image: [ClipWords.size(of: clip), ClipWords.bytes(clip.byteCount)].compactMap(\.self).joined(separator: "  ·  ")
        case .text, .code: clip.text.utf8.count > 200 ? L("\(clip.text.count.formatted()) caracteres", "\(clip.text.count.formatted()) characters") : nil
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
                    // A small picture is not blown up beyond what it has.
                    .frame(maxWidth: CGFloat(clip.pixelWidth ?? image.width), maxHeight: CGFloat(clip.pixelHeight ?? image.height))
                    .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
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

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            LinkMark(link: link, size: 34)
            Text(title).nText(.display, NTheme.textPrimary).lineLimit(3)
            Text(address).font(NTypeface.mono(12)).foregroundStyle(NTheme.textSecondary).lineLimit(6).lineSpacing(3)
        }
        .textSelection(.enabled)
        .suppressesSystemMenu()
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.bottom, NTheme.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct FilesLook: View {
    let files: [URL]
    let onReveal: @MainActor (URL) -> Void

    var body: some View {
        NScroll {
            LazyVStack(spacing: 0) {
                ForEach(Array(files.enumerated()), id: \.offset) { _, file in
                    NRow(file.lastPathComponent, subtitle: Self.place(of: file)) {
                        onReveal(file)
                    } leading: {
                        FileIcon(url: file, size: 28)
                    } trailing: {
                        Image(systemName: "folder").font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textTertiary)
                    }
                    .accessibilityHint(L("Mostra no Finder", "Shows it in the Finder"))
                }
            }
            .padding(.horizontal, NTheme.Space.inset)
            .padding(.vertical, NTheme.Space.s)
        }
    }

    /// The folder as people say it: "~/Desktop".
    private static func place(of file: URL) -> String {
        let folder = file.deletingLastPathComponent().path, home = FileManager.default.homeDirectoryForCurrentUser.path
        return folder == home || folder.hasPrefix(home + "/") ? "~" + folder.dropFirst(home.count) : folder
    }
}
