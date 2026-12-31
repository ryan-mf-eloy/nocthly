import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One thing that was copied, as itself. A click copies it again, a drag takes it elsewhere, and the rest comes with the pointer.
struct ClipTile: View {
    let tile: ClipPlan.Tile
    let model: ClipboardModel
    let words: [String]
    /// The keyboard is here.
    let isCurrent: Bool
    let onCopy: @MainActor (_ asPlainText: Bool) -> Void
    @State private var isPressed = false
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    private var clip: Clip { tile.clip }

    var body: some View {
        described(
            surface
                .modifier(Grab(clip: clip, model: model, onClick: tap))
                .overlay(alignment: .bottomTrailing) { actions }
                .overlay(alignment: .topTrailing) {
                    if tile.face.isCut, isPicture {
                        enlarge.background(.black.opacity(0.62), in: Circle()).padding(4).modifier(Shown(isOn: showsActions))
                    }
                }
                .onHover { isOver in
                    if isOver { model.hoveredID = clip.id } else if model.hoveredID == clip.id { model.hoveredID = nil }
                }
                .scaleEffect(reduceMotion ? 1 : isPressed ? 0.965 : isActive ? 1.015 : 1)
                .shadow(color: .black.opacity(isActive ? 0.6 : 0), radius: 12, y: 6)
                .nAnimation(.press, value: isActive)
                .nAnimation(.press, value: isPressed)
                .nAnimation(.control, value: sign)
        )
        .task(id: isActive) { if isActive { await model.prepareToDrag(clip) } }
    }

    private var surface: some View {
        ClipFaceView(
            clip: clip, face: tile.face, words: words, pictures: model.pictures, file: { model.services.clips.imageURL(for: clip.id) }, preview: model.previews[clip.id],
            size: tile.frame.size, isActive: showsActions
        )
            .frame(width: tile.frame.width, height: tile.frame.height, alignment: .topLeading)
            .overlay(alignment: .bottom) { shade }
            .overlay(alignment: .bottomLeading) { foot }
            .background(NTheme.textPrimary.opacity(isActive ? 0.11 : 0.075))
            .background { if clip.kind == .link { SiteVisit(clip: clip, model: model) } }
            .clipShape(shape)
            .overlay { edge }
            .overlay { if let sign { CopyRing().id(sign.turn) } }
            .contentShape(shape)
    }

    private var sign: ClipboardModel.Sign? { model.sign.flatMap { $0.id == clip.id ? $0 : nil } }
    private var isActive: Bool { model.hoveredID == clip.id }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }

    /// The dark line inside the white one keeps it visible on a white picture.
    @ViewBuilder private var edge: some View {
        if isCurrent {
            shape.inset(by: 2).strokeBorder(.black.opacity(0.7), lineWidth: 1.5)
            shape.strokeBorder(NTheme.textPrimary, lineWidth: 2)
        } else if isFilled {
            shape.strokeBorder(NTheme.line, lineWidth: NTheme.hairline)
        }
    }

    private var isPicture: Bool { tile.face.look == .image }

    /// An image or a colour has no ground of its own for what is written on it.
    private var isFilled: Bool {
        switch tile.face.look {
        case .image, .color: true
        default: false
        }
    }

    @ViewBuilder private var shade: some View {
        if isPicture || (isFilled && isActive && sign == nil) {
            LinearGradient(colors: [.black.opacity(0), .black.opacity(isActive ? 0.5 : 0.42), .black.opacity(isActive ? 0.8 : 0.78)], startPoint: .top, endPoint: .bottom)
                .frame(height: 52)
                .allowsHitTesting(false)
        }
    }

    // MARK: Where it came from, or that it is copied

    @ViewBuilder private var foot: some View {
        let ink = ink
        Group {
            if let sign {
                CopySign(isPlain: sign.isPlain, ink: ink).id(sign.turn).transition(.opacity)
            } else if !isActive || tile.frame.width - buttonsWidth > 74 {
                HStack(spacing: 5) {
                    if let source = clip.source { NAppIcon(source.bundleID, name: source.name, size: 14) }
                    Text(ClipWords.moment(of: clip, now: model.now(), calendar: model.calendar))
                        .font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(ink.opacity(isFilled ? 0.86 : 0.62)).lineLimit(1)
                }
                .transition(.opacity)
            }
        }
        .frame(height: 16)
        .padding(.horizontal, 11)
        .padding(.bottom, 8)
        .allowsHitTesting(false)
    }

    private var ink: Color {
        // Under the pointer a colour gets a shade, and what is on it is light again.
        if case .color(let value) = tile.face.look, !isActive || sign != nil { return value.ink }
        return NTheme.textPrimary
    }

    // MARK: Under the pointer

    private var buttonsWidth: CGFloat { ClipFace.width(ofButtons: tile.face.buttons(of: clip)) }

    private var actions: some View {
        HStack(spacing: 0) {
            if tile.face.isCut, !isPicture { enlarge }
            NIconButton(clip.isPinned ? "pin.fill" : "pin", label: clip.isPinned ? L("Soltar", "Unpin") : L("Fixar", "Pin")) {
                Task { await model.togglePin(clip) }
            }
            if clip.hasFormatting {
                NIconButton("textformat", label: L("Copiar só o texto", "Copy the text only")) { onCopy(true) }
            }
            NIconButton("bubble.left", label: L("Perguntar sobre isto", "Ask about this")) { Task { await model.ask(about: clip) } }
            NIconButton("trash", label: L("Apagar", "Delete")) { Task { await model.delete(clip) } }
        }
        .padding(2)
        .modifier(Shown(isOn: showsActions))
    }

    /// Only for what does not fit in the tile.
    private var enlarge: some View {
        NIconButton("arrow.up.left.and.arrow.down.right", label: L("Ver maior", "See it larger")) { model.look(at: clip) }
    }

    /// Buttons that come with the pointer. VoiceOver has them as actions of the tile.
    private struct Shown: ViewModifier {
        let isOn: Bool
        func body(content: Content) -> some View { content.opacity(isOn ? 1 : 0).allowsHitTesting(isOn).accessibilityHidden(true) }
    }

    private var showsActions: Bool { isActive && sign == nil }

    private func tap() {
        isPressed = true
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            isPressed = false
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        onCopy(NSEvent.modifierFlags.contains(.option))
    }

    // MARK: VoiceOver

    private func described(_ content: some View) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ClipWords.description(of: clip, face: tile.face, preview: model.previews[clip.id], now: model.now()))
            .accessibilityHint(L("Copia de novo", "Copies it again"))
            .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onCopy(false) }
            .accessibilityActions {
                Button(L("Ver maior", "See it larger")) { model.look(at: clip) }
                Button(clip.isPinned ? L("Soltar", "Unpin") : L("Fixar", "Pin")) { Task { await model.togglePin(clip) } }
                if clip.hasFormatting { Button(L("Copiar só o texto", "Copy the text only")) { onCopy(true) } }
                Button(L("Perguntar sobre isto", "Ask about this")) { Task { await model.ask(about: clip) } }
                Button(L("Apagar", "Delete")) { Task { await model.delete(clip) } }
            }
    }
}

extension NColorValue {
    /// Black or white, whichever reads better on this colour.
    nonisolated var ink: Color { contrast(on: NColorValue(white: 0)) > contrast(on: NColorValue(white: 1)) ? .black : .white }
}

/// Clicks and drags of a tile. Not a `Button`: it would keep the press to itself and the drag would never start.
private struct Grab: ViewModifier {
    let clip: Clip
    let model: ClipboardModel
    let onClick: @MainActor () -> Void

    func body(content: Content) -> some View {
        let files = clip.fileURLs
        if files.count > 1 {
            content.overlay { FilesDragSource(files: files, onClick: onClick) }
        } else {
            content.onTapGesture(perform: onClick).onDrag { model.dragged(clip) }
        }
    }
}

/// Says that it is copied, and what comes next.
private struct CopySign: View {
    let isPlain: Bool
    let ink: Color

    var body: some View {
        HStack(spacing: 6) {
            NCheckmark(size: 11, color: ink)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) {
                    done
                    Text(L("⌘V cola", "⌘V pastes")).nText(.caption, ink.opacity(0.62)).fixedSize()
                }
                done
            }
        }
    }

    private var done: some View {
        Text(isPlain ? L("Texto copiado", "Text copied") : L("Copiado", "Copied")).nText(.captionStrong, ink).fixedSize()
    }
}

/// A ring that leaves the tile as the copy does.
private struct CopyRing: View {
    @State private var isGone = false
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous)
            .stroke(NTheme.textPrimary, lineWidth: isGone ? 0.5 : 2.5)
            .scaleEffect(x: isGone && !reduceMotion ? 1.05 : 1, y: isGone && !reduceMotion ? 1.09 : 1)
            .opacity(isGone ? 0 : 0.95)
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 0.6)) { isGone = true } }
    }
}
