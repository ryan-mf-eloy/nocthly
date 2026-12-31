import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A small version of a picture that goes with a question, decoded away from the interface.
struct ImageThumbnail: View {
    private let id: String
    private let label: String
    private let side: CGFloat
    private let onOpen: (@MainActor () -> Void)?
    private let onRemove: (@MainActor () -> Void)?
    private let load: @Sendable (_ pixels: Int) async -> NSImage?
    @State private var thumbnail: NSImage?
    @State private var isHovered = false
    @Environment(\.displayScale) private var scale

    init(_ image: AttachedImage, side: CGFloat, onRemove: (@MainActor () -> Void)? = nil) {
        id = image.id
        label = L("Imagem anexada", "Attached image")
        self.side = side
        onOpen = nil
        self.onRemove = onRemove
        load = { await ImageCodec.thumbnail(of: image.attachment.data, pixels: $0) }
    }

    /// A picture that is a file of the conversation.
    init(
        _ file: FileAttachment, in attachments: (any AttachmentsRepository)?, side: CGFloat, onOpen: (@MainActor () -> Void)? = nil,
        onRemove: (@MainActor () -> Void)? = nil
    ) {
        id = file.id.uuidString
        label = file.name
        self.side = side
        self.onOpen = onOpen
        self.onRemove = onRemove
        load = { pixels in
            guard let url = await attachments?.url(for: file.id) else { return nil }
            return await ImageCodec.thumbnail(of: url, pixels: pixels)
        }
    }

    var body: some View {
        Group {
            if let onOpen { Button(action: onOpen) { picture }.buttonStyle(.plain) } else { picture }
        }
        .overlay(alignment: .topTrailing) {
            if let onRemove { NCornerRemove(label: L("Remover imagem", "Remove image"), isLit: isHovered, action: onRemove) }
        }
        .onHover { isHovered = $0 }
        .animation(NMotion.fade, value: thumbnail == nil)
        .animation(NMotion.hover, value: isHovered)
        .task(id: id) { thumbnail = await load(Int(side * scale * 1.5)) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var picture: some View {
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
        .overlay { shape.strokeBorder(onOpen != nil && isHovered ? NTheme.textTertiary : NTheme.line) }
        .contentShape(shape)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }
}
