import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A recording in the panel: watch it, cut the ends, take it elsewhere.
struct RecordingDetailView: View {
    @Bindable var model: RecordingDetailModel
    let notch: NotchModel
    @FocusState private var isFocused: Bool

    private static let controls: CGFloat = 46

    var body: some View {
        NScreen(notch, back: NBack(L("Capturas", "Captures")) { [model] in model.onClose() }) {
            if model.phase == .ready { actions }
        } content: {
            VStack(spacing: NTheme.Space.m) {
                picture
                if model.phase == .ready { controls }
            }
            .padding(.top, NTheme.Space.s)
            .padding(.bottom, NTheme.Space.xl)
            .padding(.horizontal, NTheme.Space.inset)
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { press in handle(press) }
        .onAppear { notch.fitPanel(height: Self.height(of: model.item, in: notch)) }
        .task {
            isFocused = true
            await model.load()
        }
        .onDisappear { model.close() }
        .nToast($model.toast)
        .nConfirm(
            isPresented: $model.isConfirmingReplace,
            title: L("Substituir o vídeo pelo corte?", "Replace the video with the cut?"),
            message: L("O resto é apagado. Não dá para desfazer.", "The rest is deleted. This cannot be undone."),
            confirmTitle: L("Substituir", "Replace"), isDestructive: true
        ) { model.saveCut(replacing: true) }
        .onChange(of: model.isConfirmingReplace) { _, isAsking in if !isAsking { isFocused = true } }
    }

    /// The video as wide as the panel allows, and nothing around it.
    static func height(of item: CaptureItem, in notch: NotchModel) -> CGFloat {
        let header = max(notch.notchSize.height, 30) + NTheme.Space.xs
        let video = (NotchLayout.panelWidth - NTheme.Space.inset * 2) / max(ratio(of: item), 1)
        let height = header + NTheme.Space.s + video + NTheme.Space.m + controls + NTheme.Space.xl
        return min(height, NotchLayout.panelHeights.upperBound)
    }

    // MARK: Header

    private var actions: some View {
        HStack(spacing: 2) {
            NIconButton("doc.on.doc", label: L("Copiar", "Copy")) { Task { await model.copy() } }
            DragHandle(label: L("Arrastar o vídeo para outro app", "Drag the video into another app")) { [weak model] in model?.fileToDrag() }
            NMenu(items, label: L("Mais opções", "More options"), width: 230, alignment: .trailing) { isOpen in
                MenuTriggerDots(isOpen: isOpen).onChange(of: isOpen) { _, isOpen in if !isOpen { isFocused = true } }
            }
            NButton(L("Pronto", "Done"), kind: .primary, size: .small, isLoading: model.progress != nil) {
                model.finish()
                if model.progress == nil { notch.returnKeyboard() }
            }
            .padding(.leading, 6)
            .nHeaderEdge()
        }
    }

    private var items: [NMenuItem] {
        var items: [NMenuItem] = []
        if model.trim.isTrimmed {
            items = [
                NMenuItem(L("Desfazer o corte", "Undo the cut"), symbol: "arrow.counterclockwise") { model.resetTrim() },
                NMenuItem(L("Substituir o original", "Replace the original"), symbol: "scissors", isEnabled: model.canSaveCut) {
                    model.isConfirmingReplace = true
                },
                .separator,
            ]
        }
        return items + [
            NMenuItem(L("Mostrar no Finder", "Show in Finder"), symbol: "folder") { model.reveal() },
            NMenuItem(L("Abrir em outro app", "Open in another app"), symbol: "arrow.up.forward.app") { model.openOutside() },
        ]
    }

    // MARK: Picture

    private var picture: some View {
        ZStack {
            switch model.phase {
            case .loading: opening
            case .failed(let message):
                NEmptyState(
                    L("Não deu para abrir o vídeo", "The video could not be opened"), message: message, symbol: "video.slash",
                    actionTitle: L("Tentar de novo", "Try again")
                ) { Task { await model.load() } }
            case .ready: video
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var opening: some View {
        if let preview = model.preview {
            Image(decorative: preview, scale: 1).resizable().aspectRatio(contentMode: .fit).clipShape(shape)
                .padding(.bottom, Self.controls + NTheme.Space.m)
                .accessibilityLabel(L("Abrindo o vídeo", "Opening the video"))
        } else {
            LateSpinner(label: L("Abrindo o vídeo", "Opening the video"))
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

    private var video: some View {
        Button { model.togglePlayback() } label: {
            ZStack {
                PlayerSurface(player: model.player)
                if !model.hasPlayed, let poster = model.poster {
                    Image(decorative: poster, scale: 2).resizable().aspectRatio(contentMode: .fit)
                }
                // Once it has been played, the frame where it stopped is what matters.
                if !model.hasPlayed {
                    Image(systemName: "play.fill")
                        .font(NTheme.Fonts.symbol(18, weight: .medium))
                        .foregroundStyle(NTheme.textPrimary)
                        .offset(x: 1.5)
                        .frame(width: 52, height: 52)
                        .background(NTheme.scrim, in: Circle())
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .aspectRatio(Self.ratio(of: model.item), contentMode: .fit)
            .clipShape(shape)
            .overlay { shape.strokeBorder(NTheme.line, lineWidth: NTheme.hairline) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .nAnimation(.control, value: model.hasPlayed)
        .accessibilityLabel(model.isPlaying ? L("Pausar", "Pause") : L("Reproduzir", "Play"))
        .accessibilityValue(CaptureText.spokenDuration(model.position))
    }

    private static func ratio(of item: CaptureItem) -> CGFloat {
        item.pixelHeight > 0 ? CGFloat(item.pixelWidth) / CGFloat(item.pixelHeight) : 16 / 9
    }

    // MARK: Controls

    /// One line: play, the video itself as a strip of frames with its handles, and where it is.
    private var controls: some View {
        HStack(spacing: NTheme.Space.m) {
            if model.progress == nil {
                NIconButton(
                    model.isPlaying ? "pause.fill" : "play.fill", label: model.isPlaying ? L("Pausar", "Pause") : L("Reproduzir", "Play"), side: 32
                ) { model.togglePlayback() }
            } else {
                NIconButton("xmark", label: L("Cancelar o corte", "Cancel the cut"), side: 32) { model.cancelCut() }
            }
            TrimBar(model: model).disabled(model.progress != nil)
            clock.frame(width: 58, alignment: .trailing)
        }
        .frame(height: Self.controls)
        .nAnimation(.control, value: model.progress != nil)
    }

    private var clock: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let progress = model.progress {
                Text(progress.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.current.locale)))
                    .font(NTheme.Fonts.number(12.5)).foregroundStyle(NTheme.textPrimary)
                    .contentTransition(.numericText(value: progress))
                    .nAnimation(.control, value: progress)
                    .accessibilityLabel(L("Salvando o corte", "Saving the cut"))
            } else {
                Text(CaptureText.preciseDuration(model.position)).font(NTheme.Fonts.number(12.5)).foregroundStyle(NTheme.textPrimary)
                // What stays, which is everything until an end is moved.
                Text(CaptureText.preciseDuration(model.trim.length)).font(NTheme.Fonts.number(11))
                    .foregroundStyle(model.trim.isTrimmed ? NTheme.textPrimary : NTheme.textTertiary)
                    .accessibilityLabel(L("Duração: \(CaptureText.spokenDuration(model.trim.length))", "Length: \(CaptureText.spokenDuration(model.trim.length))"))
            }
        }
        .lineLimit(1)
    }

    // MARK: Keys

    /// Space plays, the arrows move, I and O mark where the cut begins and ends.
    private func handle(_ press: KeyPress) -> KeyPress.Result {
        guard model.phase == .ready, !model.isConfirmingReplace else { return .ignored }
        if press.modifiers == .command {
            switch press.characters.lowercased() {
            case "c": Task { await model.copy() }
            case "s": if model.canSaveCut { model.finish() }
            default: return .ignored
            }
            return .handled
        }
        let step: TimeInterval = press.modifiers.contains(.shift) ? 5 : 1
        switch press.key {
        case .space: model.togglePlayback()
        case .leftArrow: seek(by: -step)
        case .rightArrow: seek(by: step)
        case "i": model.moveStart(to: model.position, isPrecise: true)
        case "o": model.moveEnd(to: model.position, isPrecise: true)
        default: return .ignored
        }
        return .handled
    }

    private func seek(by seconds: TimeInterval) {
        model.pause()
        model.seek(to: model.position + seconds)
    }
}
