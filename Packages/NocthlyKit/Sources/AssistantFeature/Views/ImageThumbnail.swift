import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A small version of an attached picture, decoded away from the interface.
struct ImageThumbnail: View {
    let image: AttachedImage
    let side: CGFloat
    var onRemove: (@MainActor () -> Void)?
    @State private var thumbnail: NSImage?
    @State private var isHovered = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        ZStack {
            NTheme.surfaceActive
            if let thumbnail {
                Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
            } else {
                Image(systemName: "photo").imageScale(.small).foregroundStyle(NTheme.textTertiary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay { shape.strokeBorder(NTheme.line) }
        .overlay(alignment: .topTrailing) {
            if let onRemove { remove(onRemove).offset(x: 8, y: -8) }
        }
        .onHover { isHovered = $0 }
        .animation(NMotion.fade, value: thumbnail == nil)
        .task(id: image.id) { thumbnail = await ImageCodec.thumbnail(of: image.attachment.data, pixels: Int(side * scale * 1.5)) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Imagem anexada", "Attached image"))
    }

    private func remove(_ action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(NTheme.Fonts.symbol(8, weight: .bold))
                .foregroundStyle(NTheme.textOnLight)
                .frame(width: 16, height: 16)
                .background(NTheme.textPrimary, in: Circle())
                // Larger than it looks, so it is easy to hit.
                .padding(6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isHovered ? 1 : 0.8)
        .accessibilityLabel(L("Remover imagem", "Remove image"))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }
}
