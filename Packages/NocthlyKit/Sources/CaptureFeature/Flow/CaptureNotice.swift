import Accessibility
import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The notice of a capture: the picture itself, large enough to be recognised, and what usually comes next as icons.
/// A click on the picture opens it, and a drag takes it to another app.
///
/// The shell draws it for every `Peek` with a `picture`.
public struct CaptureNotice: View {
    private let peek: Peek
    private let thumbnails: ThumbnailStore
    private let onOpen: @MainActor () -> Void
    private let onAction: @MainActor (Peek.Action) -> Void
    private let onDismiss: @MainActor () -> Void
    @State private var image: CGImage?
    @State private var isHovered = false
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    public init(
        peek: Peek, onOpen: @escaping @MainActor () -> Void, onAction: @escaping @MainActor (Peek.Action) -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.init(peek: peek, thumbnails: .shared, onOpen: onOpen, onAction: onAction, onDismiss: onDismiss)
    }

    init(
        peek: Peek, thumbnails: ThumbnailStore, onOpen: @escaping @MainActor () -> Void, onAction: @escaping @MainActor (Peek.Action) -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.peek = peek
        self.thumbnails = thumbnails
        self.onOpen = onOpen
        self.onAction = onAction
        self.onDismiss = onDismiss
    }

    public var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.l) {
            if let picture = peek.picture { frame(of: picture) }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: NTheme.Space.s) {
                    NCheckmark(size: 11)
                    Text(peek.title).nText(.title, NTheme.textPrimary).lineLimit(1)
                    Spacer(minLength: 0)
                    NIconButton("xmark", label: L("Dispensar", "Dismiss"), action: onDismiss)
                }
                Spacer(minLength: 0)
                HStack(spacing: NTheme.Space.xs) {
                    ForEach(peek.actions) { action in
                        NIconButton(action.symbol ?? "circle", label: action.title, side: 32) { onAction(action) }
                    }
                }
                // The drawings line up with the text above, not the room around them.
                .padding(.leading, -8)
            }
            .frame(height: NotchLayout.noticePicture)
        }
        .padding(.leading, NTheme.Space.inset)
        .padding(.trailing, NTheme.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(peek.title)
        .onAppear { AccessibilityNotification.Announcement(peek.title).post() }
    }

    /// A tall picture keeps its shape, a wide one is cut at the sides.
    private func width(of picture: Peek.Picture) -> CGFloat {
        min(max(NotchLayout.noticePicture * picture.ratio, 72), 176).rounded()
    }

    private func frame(of picture: Peek.Picture) -> some View {
        let shape = RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous)
        return Color.clear
            .frame(width: width(of: picture), height: NotchLayout.noticePicture)
            .overlay {
                if let image { Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill).transition(.opacity) }
            }
            .background(NTheme.surface)
            .overlay(alignment: .bottomLeading) { length(of: picture) }
            .clipShape(shape)
            .overlay { shape.strokeBorder(NTheme.textPrimary.opacity(isHovered ? 0.5 : 0.13), lineWidth: isHovered ? 1 : NTheme.hairline) }
            .contentShape(shape)
            .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1)
            .onTapGesture(perform: onOpen)
            .onDrag { CaptureStore.exists(picture.url) ? NSItemProvider(object: picture.url as NSURL) : NSItemProvider() }
            .onHover { isHovered = $0 }
            .nAnimation(.press, value: isHovered)
            .task(id: picture) {
                let item = CaptureItem(
                    kind: picture.duration == nil ? .screenshot : .recording, fileURL: picture.url, pixelWidth: 0, pixelHeight: 0
                )
                if let ready = thumbnails.ready(item, side: CaptureTile.side) { return self.image = ready }
                let image = await thumbnails.image(for: item, side: CaptureTile.side)
                withAnimation(NMotion.fade) { self.image = image }
            }
            .accessibilityElement()
            .accessibilityLabel(picture.duration == nil ? L("Abrir a captura", "Open the capture") : L("Abrir o vídeo", "Open the video"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen() }
    }

    @ViewBuilder private func length(of picture: Peek.Picture) -> some View {
        if let duration = picture.duration { VideoLength(seconds: duration) }
    }
}

/// Over the corner of a video.
struct VideoLength: View {
    let seconds: TimeInterval?

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "play.fill").font(NTheme.Fonts.symbol(7))
            if let seconds { Text(CaptureText.duration(seconds)) }
        }
        .font(NTheme.Fonts.number(11))
        .foregroundStyle(NTheme.textPrimary)
        .padding(.horizontal, 7)
        .frame(height: 18)
        .background(NTheme.scrim, in: Capsule())
        .padding(6)
    }
}
