import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What to capture and how, in one strip that floats over the overlay.
struct PickerBar: View {
    let model: RegionPickerModel
    /// Every display has a strip and one shows. The others must not listen to the microphone.
    let isHere: Bool

    var body: some View {
        HStack(spacing: 0) {
            if case .countdown = model.step {
                cancel.transition(.opacity)
            } else {
                choices.transition(.opacity)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: PickerLayout.strip)
        .background { Capsule().fill(NTheme.panel.opacity(0.92)) }
        .overlay { Capsule().strokeBorder(NTheme.textPrimary.opacity(0.13), lineWidth: NTheme.hairline) }
        .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
        .fixedSize()
        .nAnimation(.page, value: model.purpose)
        .nAnimation(.page, value: model.step == .choosing)
        .nAnimation(.control, value: model.showsConfirm)
        .task(id: isHere && model.wantsMicrophoneLevel) { if isHere { await model.followMicrophone() } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Opções de captura", "Capture options"))
    }

    private var choices: some View {
        HStack(spacing: 0) {
            ForEach(Array(CaptureMode.allCases.enumerated()), id: \.element) { index, mode in
                NIconButton(mode.symbol, label: "\(mode.title)  \(index + 1)", side: 32, isSelected: model.mode == mode) { model.choose(mode) }
            }
            StripLine()
            NIconButton("camera", label: L("Imagem  R", "Image  R"), side: 32, isSelected: model.purpose == .screenshot) { model.choose(.screenshot) }
            NIconButton("video", label: L("Vídeo  R", "Video  R"), side: 32, isSelected: model.purpose == .recording) { model.choose(.recording) }
                .disabled(!model.canRecord)
            if model.purpose == .recording { recording.transition(.opacity.combined(with: .offset(x: -14))) }
            if model.purpose == .screenshot, model.showsConfirm {
                NIconButton("checkmark", label: L("Capturar  ↩", "Capture  ↩"), kind: .primary, side: 32) { model.confirm() }
                    .padding(.leading, 6)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            StripLine()
            cancel
        }
    }

    private var cancel: some View {
        NIconButton("xmark", label: L("Cancelar  esc", "Cancel  esc"), side: 32) { model.press(.cancel) }
    }

    private var recording: some View {
        HStack(spacing: 0) {
            StripLine()
            SoundToggle(
                symbol: model.recordsMicrophone ? "mic.fill" : "mic.slash", isOn: model.recordsMicrophone, level: model.microphoneLevel,
                label: model.recordsMicrophone ? L("Com a sua voz  M", "With your voice  M") : L("Sem a sua voz  M", "Without your voice  M")
            ) { model.recordsMicrophone.toggle() }
            SoundToggle(
                symbol: model.recordsSystemAudio ? "speaker.wave.2.fill" : "speaker.slash", isOn: model.recordsSystemAudio, level: nil,
                label: model.recordsSystemAudio ? L("Com o som do Mac  S", "With the sound of the Mac  S")
                    : L("Sem o som do Mac  S", "Without the sound of the Mac  S")
            ) { model.recordsSystemAudio.toggle() }
            SoundToggle(
                symbol: "timer", isOn: model.countsDown, level: nil,
                label: model.countsDown ? L("Começa em 3 segundos  T", "Starts in 3 seconds  T") : L("Começa na hora  T", "Starts right away  T")
            ) { model.countsDown.toggle() }
            RecordButton(isReady: model.canStart) { model.confirm() }.padding(.leading, 6)
        }
    }
}

private struct StripLine: View {
    var body: some View { NDivider(isVertical: true).frame(height: 18).padding(.horizontal, 6) }
}

/// On is bright, off is quiet, and what is heard shows beside it.
private struct SoundToggle: View {
    let symbol: String
    let isOn: Bool
    let level: Float?
    let label: String
    let action: @MainActor () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(NTheme.Fonts.symbol(13.5))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 20)
                if let level {
                    Waveform(level: max(level, 0.08), bars: 4, color: NTheme.success, barWidth: 2, spacing: 2)
                        .frame(height: 14)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .foregroundStyle(isOn || isHovered ? NTheme.textPrimary : NTheme.textTertiary)
            .padding(.horizontal, 6)
            .frame(height: 32)
            .background(NTheme.textPrimary.opacity(isHovered ? 0.08 : 0), in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(FadingPress())
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isHovered)
        .nAnimation(.control, value: isOn)
        .nAnimation(.control, value: level == nil)
        .nTooltip(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
    }
}

/// The one everybody knows.
private struct RecordButton: View {
    let isReady: Bool
    let action: @MainActor () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(NTheme.textPrimary.opacity(isReady ? 0.9 : 0.3), lineWidth: 1.5)
                Circle().fill(Color.recording).padding(4).scaleEffect(isHovered && isReady ? 0.9 : 1)
            }
            .frame(width: 30, height: 30)
            .opacity(isReady ? 1 : 0.45)
            .contentShape(Circle())
        }
        .buttonStyle(FadingPress())
        .disabled(!isReady)
        .onHover { isHovered = $0 }
        .nAnimation(.press, value: isHovered)
        .nAnimation(.control, value: isReady)
        .nTooltip(L("Gravar  ↩", "Record  ↩"))
        .accessibilityLabel(L("Gravar", "Record"))
    }
}

/// What to do, in the first captures only.
struct PickerHint: View {
    let model: RegionPickerModel

    var body: some View {
        Text(words)
            .nText(.label, NTheme.textPrimary)
            .padding(.horizontal, NTheme.Space.m)
            .frame(height: 24)
            .background(NTheme.panel.opacity(0.72), in: Capsule())
            .fixedSize()
            .contentTransition(.opacity)
            .nAnimation(.control, value: words)
    }

    private var words: String {
        switch model.mode {
        case .area where model.showsConfirm: L("Ajuste pelos cantos", "Adjust the corners")
        case .area: L("Arraste para escolher", "Drag to choose")
        case .window: L("Clique em uma janela", "Click a window")
        case .screen: L("Clique na tela", "Click the screen")
        }
    }
}
