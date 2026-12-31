import AppKit
import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Marks up a capture: the picture and, floating below it, the tools. The same view fills the panel of the notch and
/// a window of its own.
struct AnnotationEditorView: View {
    enum Placement: Hashable { case panel, window }

    @Bindable var model: AnnotationEditorModel
    let placement: Placement
    /// Moves the editing from the panel to a window of its own.
    var onOpenWindow: (@MainActor () -> Void)?

    var body: some View {
        Group {
            switch placement {
            case .panel:
                NScreen(model.notch, back: NBack(L("Capturas", "Captures")) { [model] in model.close() }) {
                    actions
                } content: {
                    EditorStage(model: model, placement: placement)
                }
            case .window:
                VStack(spacing: 0) {
                    windowHeader
                    EditorStage(model: model, placement: placement)
                }
                .background { NTheme.panel }
                .ignoresSafeArea()
                .background { WindowButtonsHider() }
            }
        }
        .task { await model.load() }
        .nToast($model.toast)
        .onAppear { fitPanel() }
        .onChange(of: model.viewport.visible) { fitPanel() }
        .onChange(of: model.phase) { fitPanel() }
        .onChange(of: model.typing != nil) { _, isTyping in
            // A double click on a text, or Return: the pointer was not at a place to write.
            if isTyping, placement == .panel { model.notch.send(.borrowKeyboard) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Editor de captura", "Capture editor"))
    }

    private var actions: some View { EditorActions(model: model, placement: placement, onOpenWindow: onOpenWindow) }

    private var windowHeader: some View {
        HStack(spacing: NTheme.Space.s) {
            NIconButton("xmark", label: L("Fechar", "Close")) { model.close() }
            Text(CaptureText.moment(model.item.createdAt)).nText(.label, NTheme.textSecondary).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: NTheme.Space.l)
            actions
        }
        .padding(.horizontal, NTheme.Space.m)
        .frame(height: EditorMetrics.windowHeader)
    }

    private func fitPanel() {
        guard placement == .panel else { return }
        guard model.phase == .ready else { return model.notch.fitPanel(height: nil) }
        let scale = max(model.scale, 0.1)
        let size = model.viewport.visible.size
        model.notch.fitPanel(height: EditorMetrics.panelHeight(
            forImage: CGSize(width: size.width / scale, height: size.height / scale),
            header: max(model.notch.notchSize.height, 30) + NTheme.Space.xs
        ))
    }
}

/// Undo, redo, take it elsewhere, everything else, and done.
private struct EditorActions: View {
    let model: AnnotationEditorModel
    let placement: AnnotationEditorView.Placement
    let onOpenWindow: (@MainActor () -> Void)?
    @Environment(\.nHasKeyboard) private var hasKeyboard

    var body: some View {
        if model.phase == .ready {
            HStack(spacing: 2) {
                NIconButton("arrow.uturn.backward", label: named(L("Desfazer", "Undo"), "⌘Z")) { model.undo() }
                    .disabled(!model.document.canUndo)
                NIconButton("arrow.uturn.forward", label: named(L("Refazer", "Redo"), "⇧⌘Z")) { model.redo() }
                    .disabled(!model.document.canRedo)
                DragHandle(label: L("Arrastar a imagem para outro app", "Drag the image into another app")) { [weak model] in
                    await model?.fileToDrag()
                }
                NMenu(items, label: L("Mais opções", "More options"), width: 240, alignment: .trailing) { isOpen in
                    MenuTriggerDots(isOpen: isOpen, isLoading: model.work == .sending || model.work == .attaching)
                        .onChange(of: isOpen) { _, isOpen in if !isOpen { model.onFocus() } }
                }
                NButton(L("Pronto", "Done"), kind: .primary, size: .small, isLoading: model.work == .finishing) {
                    model.run { await $0.finish() }
                }
                .padding(.leading, 6)
                .nHeaderEdge()
            }
            .task { await model.loadRecentNotes() }
        }
    }

    private func named(_ title: String, _ keys: String) -> String { hasKeyboard ? "\(title)  \(keys)" : title }

    private var items: [NMenuItem] {
        var items = [
            NMenuItem(L("Perguntar ao assistente", "Ask the assistant"), symbol: "bubble.left") { model.run { await $0.askAssistant() } },
            NMenuItem(L("Copiar o texto", "Copy the text"), symbol: "text.viewfinder") { model.run { await $0.readText() } },
            NMenuItem(L("Salvar uma cópia", "Save a copy"), symbol: "plus.square.on.square", shortcut: hasKeyboard ? "⇧⌘S" : nil) {
                model.run { await $0.saveCopy() }
            },
            NMenuItem(L("Mostrar no Finder", "Show in Finder"), symbol: "folder") { [services = model.services, item = model.item] in
                services.system.revealInFinder(item.fileURL)
            },
        ]
        if let onOpenWindow {
            items.append(NMenuItem(L("Abrir em uma janela", "Open in a window"), symbol: "macwindow", action: onOpenWindow))
        }
        items += [
            .header(L("Pôr em uma nota", "Put in a note")),
            NMenuItem(L("Nova nota", "New note"), symbol: "square.and.pencil") { model.run { await $0.attach(toNote: nil) } },
        ]
        items += model.recentNotes.prefix(3).map { note in
            NMenuItem(note.title, symbol: "doc.text") { model.run { await $0.attach(toNote: note.id) } }
        }
        if model.isDirty {
            items += [
                .separator,
                NMenuItem(L("Descartar alterações", "Discard changes"), symbol: "arrow.counterclockwise", isDestructive: true) { model.discard() },
            ]
        }
        return items
    }
}

/// The dots of a menu, which turn while what was chosen in it is on its way.
struct MenuTriggerDots: View {
    let isOpen: Bool
    var isLoading = false
    @State private var isHovered = false

    var body: some View {
        ZStack {
            if isLoading {
                NSpinner(size: 13).transition(.opacity)
            } else {
                Image(systemName: "ellipsis").font(NTheme.Fonts.symbol(13.5))
                    .foregroundStyle(isOpen || isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                    .transition(.opacity)
            }
        }
        .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
        .background(NTheme.textPrimary.opacity(isOpen ? 0.14 : isHovered ? 0.08 : 0), in: Circle())
        .contentShape(Circle())
        .onHover { isHovered = $0 }
        .nAnimation(.control, value: isLoading)
        .animation(NMotion.hover, value: isHovered)
    }
}

/// The canvas and what floats over it.
private struct EditorStage: View {
    let model: AnnotationEditorModel
    let placement: AnnotationEditorView.Placement

    var body: some View {
        ZStack {
            switch model.phase {
            case .loading: opening
            case .failed(let message):
                NEmptyState(
                    L("Não deu para abrir a captura", "The capture could not be opened"), message: message,
                    symbol: "photo.badge.exclamationmark", actionTitle: L("Tentar de novo", "Try again")
                ) { model.run { await $0.load() } }
            case .ready:
                AnnotationCanvas(model: model)
                    .keyboardZone(model.tool == .text)
                    .overlay(alignment: .topTrailing) { corner.padding(.top, NTheme.Space.m).padding(.trailing, NTheme.Space.inset) }
                    .overlay(alignment: .bottom) { EditorStrip(model: model).padding(.bottom, EditorMetrics.stripMargin) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onAppear { model.place(insets) }
    }

    private var insets: EditorViewport.Insets { placement == .panel ? EditorMetrics.panelInsets : EditorMetrics.windowInsets }

    /// The small picture of the library is there at once, in the place of the large one.
    @ViewBuilder private var opening: some View {
        if let preview = model.preview {
            Image(decorative: preview, scale: 1).resizable().aspectRatio(contentMode: .fit)
                .padding(.top, insets.top).padding(.bottom, insets.bottom).padding(.horizontal, insets.sides)
                .accessibilityLabel(L("Abrindo a captura", "Opening the capture"))
        } else {
            LateSpinner(label: L("Abrindo a captura", "Opening the capture"))
        }
    }

    private var corner: some View {
        ZStack(alignment: .topTrailing) {
            if let text = model.text {
                FoundTextCard(text: text) {
                    model.text = nil
                    model.onFocus()
                }
                .transition(.floating)
            } else if !model.viewport.isFitting {
                ZoomChip(model: model).transition(.opacity)
            }
        }
        .nAnimation(.control, value: model.text)
        .nAnimation(.control, value: model.viewport.isFitting)
    }
}

/// How large the picture is, while it is not whole. A click shows all of it again.
private struct ZoomChip: View {
    let model: AnnotationEditorModel

    var body: some View {
        Button { model.zoomToFit() } label: {
            Text("\(model.viewport.percent)%")
                .font(NTheme.Fonts.number(11))
                .foregroundStyle(NTheme.textPrimary)
                .contentTransition(.numericText())
                .padding(.horizontal, 10)
                .frame(height: 24)
                .floatingSurface(cornerRadius: 12)
                .frame(minHeight: NTheme.minimumTarget)
                .contentShape(Capsule())
        }
        .buttonStyle(FadingPress())
        .nTooltip(L("Ver inteira", "See all of it"))
        .accessibilityLabel(L("Zoom", "Zoom"))
        .accessibilityValue("\(model.viewport.percent)%")
        .accessibilityAdjustableAction { model.zoom(by: $0 == .increment ? 1.25 : 0.8) }
    }
}

/// What the image says. It is copied already; here a part of it can be chosen.
private struct FoundTextCard: View {
    let text: AnnotationEditorModel.FoundText
    let onClose: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            switch text {
            case .reading:
                Text(L("Lendo a imagem", "Reading the image")).nText(.body, NTheme.textPrimary).nShimmer()
                    .frame(height: NTheme.minimumTarget)
            case .found(let words):
                HStack(spacing: NTheme.Space.s) {
                    NCheckmark(size: 11)
                    Text(L("Texto copiado", "Text copied")).nText(.label, NTheme.textPrimary)
                    Spacer(minLength: 0)
                    NIconButton("xmark", label: L("Fechar", "Close"), action: onClose)
                }
                NScroll(fade: 12) {
                    Text(words).nText(.body, NTheme.textSecondary).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 150)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, NTheme.Space.l)
        .padding(.trailing, text == .reading ? NTheme.Space.l : NTheme.Space.s)
        .padding(.top, 6)
        .padding(.bottom, text == .reading ? 6 : NTheme.Space.l)
        .frame(maxWidth: text == .reading ? nil : 250, alignment: .leading)
        .floatingSurface()
        .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
        .accessibilityElement(children: .contain)
    }
}

struct FadingPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).animation(NMotion.hover, value: configuration.isPressed)
    }
}

/// The header has its own button to close, in the same place and in the look of the rest.
private struct WindowButtonsHider: NSViewRepresentable {
    func makeNSView(context: Context) -> HiderView { HiderView() }
    func updateNSView(_ view: HiderView, context: Context) {}

    final class HiderView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.standardWindowButton(.closeButton)?.isHidden = true
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
