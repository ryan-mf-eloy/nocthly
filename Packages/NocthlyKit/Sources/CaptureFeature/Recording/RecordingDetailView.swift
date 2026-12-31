import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A recording inside the panel: watch it, cut the ends, take it elsewhere.
struct RecordingDetailView: View {
    @Bindable var model: RecordingDetailModel
    let notchHeight: CGFloat
    let onBack: @MainActor () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            header
            picture
            controls
        }
        .padding(.bottom, NTheme.Space.l)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { press in handle(press) }
        .task {
            isFocused = true
            await model.load()
        }
        .onDisappear { model.close() }
        .nToast($model.toast)
        .nConfirm(
            isPresented: $model.isConfirmingReplace,
            title: L("Substituir o vídeo pelo corte?", "Replace the video with the cut?"),
            message: L("O resto da gravação é apagado e não dá para desfazer.", "The rest of the recording is deleted. This cannot be undone."),
            confirmTitle: L("Substituir", "Replace"), isDestructive: true
        ) { model.saveCut(replacing: true) }
        .onChange(of: model.isConfirmingReplace) { _, isAsking in if !isAsking { isFocused = true } }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: NTheme.Space.s) {
            NIconButton("chevron.left", label: L("Voltar", "Back"), action: onBack)
            Text(CaptureText.moment(model.item.createdAt))
                .font(NTheme.Fonts.headline).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 200)
            if model.phase == .ready { actions }
        }
        .padding(.leading, NTheme.Space.m)
        .padding(.trailing, NTheme.Space.l)
        .frame(height: max(notchHeight, 32))
    }

    private var actions: some View {
        HStack(spacing: 2) {
            NMenu(items, label: L("Mais opções", "More options"), width: 240, alignment: .trailing) { isOpen in
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NTheme.textPrimary.opacity(isOpen ? 1 : 0.78))
                    .frame(width: 28, height: 28)
                    .background(isOpen ? NTheme.surfaceActive : .clear, in: Circle())
                    .onChange(of: isOpen) { _, isOpen in if !isOpen { isFocused = true } }
            }
            NIconButton("doc.on.doc", label: L("Copiar vídeo", "Copy video")) { Task { await model.copy() } }
            NButton(L("Salvar corte", "Save cut"), kind: .primary, size: .small) { model.saveCut(replacing: false) }
                .disabled(!model.canSaveCut)
                .padding(.leading, 6)
        }
    }

    private var items: [NMenuItem] {
        [
            NMenuItem(L("Substituir pelo corte…", "Replace with the cut…"), symbol: "scissors", isEnabled: model.canSaveCut) {
                model.isConfirmingReplace = true
            },
            .separator,
            NMenuItem(L("Mostrar no Finder", "Show in Finder"), symbol: "folder") { model.reveal() },
            NMenuItem(L("Abrir em outro app", "Open in another app"), symbol: "arrow.up.forward.app") { model.openOutside() },
        ]
    }

    // MARK: Picture

    private var picture: some View {
        ZStack {
            switch model.phase {
            case .loading:
                NSpinner(size: 20).accessibilityLabel(L("Abrindo o vídeo", "Opening the video"))
            case .failed(let message):
                NEmptyState(
                    L("Não deu para abrir o vídeo", "The video could not be opened"), message: message, symbol: "video.slash",
                    actionTitle: L("Tentar de novo", "Try again")
                ) { Task { await model.load() } }
            case .ready:
                video
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var video: some View {
        Button { model.togglePlayback() } label: {
            ZStack {
                PlayerSurface(player: model.player)
                if !model.hasPlayed, let poster = model.poster {
                    Image(decorative: poster, scale: 2).resizable().aspectRatio(contentMode: .fit)
                }
                if !model.isPlaying {
                    Image(systemName: "play.fill")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white)
                        .offset(x: 2)
                        .frame(width: 56, height: 56)
                        .background(.black.opacity(0.55), in: Circle())
                        .overlay { Circle().strokeBorder(.white.opacity(0.16)) }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .aspectRatio(ratio, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous).strokeBorder(NTheme.line) }
            .contentShape(Rectangle())
        }
        .buttonStyle(FadingPress())
        .padding(.horizontal, NTheme.Space.xl)
        .nAnimation(.control, value: model.isPlaying)
        .accessibilityLabel(model.isPlaying ? L("Pausar", "Pause") : L("Reproduzir", "Play"))
        .accessibilityValue(CaptureText.spokenDuration(model.position))
    }

    private var ratio: CGFloat {
        model.item.pixelHeight > 0 ? CGFloat(model.item.pixelWidth) / CGFloat(model.item.pixelHeight) : 16 / 9
    }

    // MARK: Controls

    @ViewBuilder private var controls: some View {
        if model.phase == .ready {
            VStack(spacing: 6) {
                TrimBar(model: model)
                HStack(spacing: NTheme.Space.s) {
                    Text(CaptureText.preciseDuration(model.position)).font(NTheme.Fonts.number(11)).foregroundStyle(NTheme.textPrimary)
                    Spacer(minLength: 0)
                    status
                    Spacer(minLength: 0)
                    Text(CaptureText.preciseDuration(model.trim.duration)).font(NTheme.Fonts.number(11)).foregroundStyle(NTheme.textSecondary)
                }
                .frame(height: 22)
            }
            .padding(.horizontal, NTheme.Space.xl)
        }
    }

    @ViewBuilder private var status: some View {
        if let progress = model.progress {
            HStack(spacing: NTheme.Space.s) {
                NProgressBar(value: progress, label: L("Salvando o corte", "Saving the cut")).frame(width: 140)
                NButton(L("Cancelar", "Cancel"), kind: .ghost, size: .small) { model.cancelCut() }
            }
        } else if model.trim.isTrimmed {
            HStack(spacing: 2) {
                Text(L("Ficam \(CaptureText.preciseDuration(model.trim.length))", "Keeps \(CaptureText.preciseDuration(model.trim.length))"))
                    .font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                NButton(L("Desfazer corte", "Undo the cut"), kind: .ghost, size: .small) { model.resetTrim() }
            }
        } else if model.trim.canTrim {
            Text(L("Arraste as pontas para cortar", "Drag the ends to cut")).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
        }
    }

    // MARK: Keys

    /// Space plays, the arrows move, I and O mark where the cut begins and ends.
    private func handle(_ press: KeyPress) -> KeyPress.Result {
        guard model.phase == .ready, !model.isConfirmingReplace else { return .ignored }
        if press.modifiers == .command {
            switch press.characters.lowercased() {
            case "c": Task { await model.copy() }
            case "s": model.saveCut(replacing: false)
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
