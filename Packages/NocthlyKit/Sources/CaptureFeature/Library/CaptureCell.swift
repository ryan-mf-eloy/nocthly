import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One capture of the history. A click opens it, a drag takes the file elsewhere, and its actions come up with the
/// pointer.
struct CaptureCell: View {
    let item: CaptureItem
    let model: CaptureHistoryModel
    let isSelected: Bool
    let onOpen: @MainActor () -> Void
    let onOpenWindow: (@MainActor () -> Void)?
    @State private var image: CGImage?
    @State private var isMissing = false
    @State private var isHovered = false
    @State private var isMenuOpen = false

    static let height: CGFloat = 98
    /// Pixels: sharp at twice the size of the cell.
    private static let side: CGFloat = 400

    private struct Version: Hashable {
        var item: CaptureItem
        var revision: Int
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            picture
            HStack(spacing: 5) {
                Text(CaptureText.time(item.createdAt)).foregroundStyle(NTheme.textSecondary)
                if model.drafts.contains(item.id) {
                    Circle().fill(NTheme.accent).frame(width: 5, height: 5)
                    Text(L("Não salva", "Not saved")).foregroundStyle(NTheme.accentText)
                }
                Spacer(minLength: 0)
            }
            .font(NTheme.Fonts.number(11, weight: .regular))
            .lineLimit(1)
            .accessibilityHidden(true)
        }
        .task(id: Version(item: item, revision: model.revision)) { await load() }
    }

    private var picture: some View {
        described(
            tile
                // Not a `Button`: it would keep the press to itself and the drag would never start.
                .onTapGesture(perform: onOpen)
                .onDrag { CaptureStore.exists(item.fileURL) ? NSItemProvider(object: item.fileURL as NSURL) : NSItemProvider() }
                .overlay(alignment: .topTrailing) { actions }
                .onHover { isHovered = $0 }
                .animation(NMotion.hover, value: isActive)
                .animation(NMotion.hover, value: isSelected)
        )
    }

    private var tile: some View {
        // An overlay takes no part in the layout: a wide picture would push the cell over its neighbours.
        Color.clear
            .frame(height: Self.height)
            .overlay { thumbnail }
            .background(NTheme.surface)
            .clipShape(shape)
            .overlay(alignment: .bottomLeading) { duration }
            .overlay { shape.strokeBorder(border, lineWidth: isSelected ? 2 : 1) }
            .contentShape(shape)
    }

    private var border: Color {
        if isSelected { return NTheme.accent }
        return isActive ? .white.opacity(0.34) : NTheme.line
    }

    private func described(_ view: some View) -> some View {
        view
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CaptureText.description(item))
            .accessibilityHint(hint)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onOpen() }
            .accessibilityAction(named: L("Copiar", "Copy")) { Task { await model.copy(item) } }
            .accessibilityAction(named: L("Mostrar no Finder", "Show in Finder")) { model.reveal(item) }
            .accessibilityAction(named: L("Remover do histórico", "Remove from the history")) { Task { await model.remove(item) } }
            .accessibilityAction(named: L("Apagar arquivo", "Delete file")) { model.deleting = item }
    }

    private var hint: String {
        isMissing ? L("O arquivo não está mais na pasta", "The file is no longer in its folder") : L("Abre a captura", "Opens the capture")
    }

    @ViewBuilder private var thumbnail: some View {
        if let image = image ?? model.thumbnails.ready(item, side: Self.side) {
            Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
        } else if isMissing {
            Image(systemName: item.kind == .screenshot ? "photo.badge.exclamationmark" : "video.slash")
                .font(.system(size: 18)).foregroundStyle(NTheme.textTertiary)
        }
    }

    @ViewBuilder private var duration: some View {
        if item.kind == .recording {
            HStack(spacing: 4) {
                Image(systemName: "play.fill").font(.system(size: 7))
                if let duration = item.duration { Text(CaptureText.duration(duration)) }
            }
            .font(NTheme.Fonts.number(10, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(height: 17)
            .background(.black.opacity(0.66), in: Capsule())
            .padding(6)
        }
    }

    /// Kept in place while hidden, so that the menu it opened does not lose its anchor.
    private var actions: some View {
        HStack(spacing: 0) {
            NIconButton("doc.on.doc", label: L("Copiar", "Copy")) { Task { await model.copy(item) } }
            NMenu(items, label: L("Mais opções", "More options"), width: 230, alignment: .trailing) { isOpen in
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NTheme.textPrimary.opacity(0.86))
                    .frame(width: 28, height: 28)
                    .onChange(of: isOpen) { _, isOpen in isMenuOpen = isOpen }
            }
        }
        .background(.black.opacity(0.74), in: Capsule())
        .padding(5)
        .opacity(isActive ? 1 : 0)
        .allowsHitTesting(isActive)
        .accessibilityHidden(true)
    }

    private var items: [NMenuItem] {
        var items = [NMenuItem(L("Abrir", "Open"), symbol: "arrow.up.left.and.arrow.down.right", action: onOpen)]
        if let onOpenWindow { items.append(NMenuItem(L("Abrir em uma janela", "Open in a window"), symbol: "macwindow", action: onOpenWindow)) }
        return items + [
            NMenuItem(L("Mostrar no Finder", "Show in Finder"), symbol: "folder") { model.reveal(item) },
            .separator,
            NMenuItem(L("Remover do histórico", "Remove from the history"), symbol: "minus.circle", shortcut: "⌫") {
                Task { await model.remove(item) }
            },
            NMenuItem(L("Apagar arquivo…", "Delete file…"), symbol: "trash", shortcut: "⌘⌫", isDestructive: true) { model.deleting = item },
        ]
    }

    private var isActive: Bool { isHovered || isMenuOpen }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

    private func load() async {
        let image = await model.thumbnails.image(for: item, side: Self.side)
        guard !Task.isCancelled, image !== self.image || isMissing != (image == nil) else { return }
        withAnimation(NMotion.fade) {
            self.image = image
            isMissing = image == nil
        }
    }
}

/// The shape of the grid while the history is read.
struct CaptureGridPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            Capsule().fill(NTheme.surface).frame(width: 46, height: 9).padding(.top, 6)
            ForEach(0..<2) { row in
                HStack(spacing: NTheme.Space.m) {
                    ForEach(0..<CaptureHistoryModel.columns, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous)
                            .fill(NTheme.surface.opacity(row == 0 ? 1 : 0.6))
                            .frame(height: CaptureCell.height)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NTheme.Space.xl)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Carregando o histórico", "Loading the history"))
    }
}
