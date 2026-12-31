import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What to capture and what to do with it, floating over the overlay.
struct PickerBar: View {
    @Bindable var model: RegionPickerModel

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            Text(hint)
                .font(NTheme.Fonts.caption)
                .foregroundStyle(NTheme.textPrimary.opacity(0.86))
                .padding(.horizontal, NTheme.Space.m)
                .frame(height: 24)
                .background(NTheme.panel.opacity(0.7), in: Capsule())
            HStack(spacing: NTheme.Space.s) {
                NSegmented(
                    CaptureMode.allCases.map { NOption($0, $0.title, symbol: $0.symbol) },
                    selection: $model.chosenMode,
                    label: L("O que capturar", "What to capture")
                )
                NSegmented(
                    [
                        NOption(.screenshot, L("Imagem", "Image"), symbol: "camera.fill"),
                        NOption(.recording, L("Vídeo", "Video"), symbol: "video.fill", isEnabled: model.canRecord),
                    ],
                    selection: $model.chosenPurpose,
                    label: L("Imagem ou vídeo", "Image or video")
                )
                if model.purpose == .recording { recordingOptions }
                if model.showsConfirm {
                    NButton(
                        model.purpose == .recording ? L("Gravar", "Record") : L("Capturar", "Capture"), kind: .primary, size: .small
                    ) { model.confirm() }
                }
                NIconButton("xmark", label: L("Cancelar (Esc)", "Cancel (Esc)")) { model.press(.cancel) }
            }
            .padding(10)
            .background(NTheme.panel.opacity(0.9), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.12)) }
            .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
        }
        .fixedSize()
        .nAnimation(.control, value: model.purpose)
        .nAnimation(.control, value: model.showsConfirm)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Opções de captura", "Capture options"))
    }

    private var recordingOptions: some View {
        HStack(spacing: 2) {
            NIconButton(
                model.recordsMicrophone ? "mic.fill" : "mic.slash", label: microphoneLabel,
                isSelected: model.recordsMicrophone
            ) { model.recordsMicrophone.toggle() }
            NIconButton(
                model.recordsSystemAudio ? "speaker.wave.2.fill" : "speaker.slash", label: audioLabel,
                isSelected: model.recordsSystemAudio
            ) { model.recordsSystemAudio.toggle() }
            NIconButton(
                "timer", label: countdownLabel,
                isSelected: model.countsDown
            ) { model.countsDown.toggle() }
        }
        .transition(.opacity)
    }

    private var microphoneLabel: String {
        model.recordsMicrophone ? L("Microfone ligado (M)", "Microphone on (M)") : L("Microfone desligado (M)", "Microphone off (M)")
    }

    private var audioLabel: String {
        model.recordsSystemAudio ? L("Áudio do Mac ligado (S)", "Mac audio on (S)") : L("Áudio do Mac desligado (S)", "Mac audio off (S)")
    }

    private var countdownLabel: String {
        model.countsDown ? L("Contagem de 3 segundos ligada (T)", "3-second countdown on (T)")
            : L("Contagem de 3 segundos desligada (T)", "3-second countdown off (T)")
    }

    private var hint: String {
        switch model.mode {
        case .area where model.showsConfirm:
            L("Ajuste pelos cantos ou com as setas. Return confirma.", "Adjust the corners or use the arrows. Return confirms.")
        case .area:
            L("Arraste para escolher a área. Espaço muda para janela.", "Drag to choose an area. Space switches to windows.")
        case .window:
            L("Clique em uma janela. Espaço volta para a área.", "Click a window. Space goes back to the area.")
        case .screen:
            L("Clique na tela que você quer.", "Click the screen you want.")
        }
    }
}
