import NocthlyCore
import NocthlyDesign
import SwiftUI

struct CaptureSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        @Bindable var settings = model.settings
        let folder = settings.settings.capture.folder
        SettingsPage {
            SettingsGroup {
                FolderRow(
                    title: L("Salvar em", "Save to"), url: folder ?? FolderText.defaultCaptures, placeholder: "",
                    onChoose: { model.chooseFolder(for: .captures) }, onReveal: { model.services.system.revealInFinder($0) }
                )
            }
            screenshots($settings.settings.capture)
            recordings($settings.settings.capture)
        }
        .modifier(FolderPicking(model: model))
    }

    private func screenshots(_ capture: Binding<AppSettings.Capture>) -> some View {
        SettingsGroup(L("Capturas de tela", "Screenshots")) {
            SettingsRow(L("Formato", "Format"), detail: formatDetail(capture.wrappedValue.imageFormat)) {
                NSegmented(
                    [NOption(.png, "PNG"), NOption(.jpeg, "JPEG"), NOption(.heic, "HEIC")],
                    selection: capture.imageFormat, label: L("Formato", "Format")
                )
            }
            NToggle(L("Abrir o editor depois", "Open the editor afterwards"), isOn: capture.opensEditor).settingsLine()
            NToggle(L("Copiar ao capturar", "Copy when captured"), isOn: capture.copiesToClipboard).settingsLine()
            NToggle(L("Mostrar o ponteiro", "Show the pointer"), isOn: capture.showsCursorInScreenshots).settingsLine()
        }
    }

    private func recordings(_ capture: Binding<AppSettings.Capture>) -> some View {
        SettingsGroup(L("Gravações", "Recordings")) {
            SettingsRow(L("Qualidade", "Quality"), detail: qualityDetail(capture.wrappedValue.recordingQuality)) {
                NSegmented(
                    [NOption(.high, L("Alta", "High")), NOption(.balanced, L("Média", "Medium")), NOption(.small, L("Leve", "Light"))],
                    selection: capture.recordingQuality, label: L("Qualidade", "Quality")
                )
            }
            SettingsRow(L("Quadros por segundo", "Frames per second"), detail: L("Mais quadros, arquivo maior", "More frames, bigger file")) {
                NSegmented(
                    FrameRates.options(current: capture.wrappedValue.framesPerSecond), selection: capture.framesPerSecond,
                    label: L("Quadros por segundo", "Frames per second")
                )
            }
            NToggle(L("Gravar o som do Mac", "Record the Mac's sound"), isOn: capture.recordsSystemAudio).settingsLine()
            NToggle(L("Gravar o microfone", "Record the microphone"), isOn: capture.recordsMicrophone).settingsLine()
            NToggle(L("Mostrar o ponteiro", "Show the pointer"), isOn: capture.showsCursorInRecordings).settingsLine()
        }
    }

    private func formatDetail(_ format: AppSettings.Capture.ImageFormat) -> String {
        switch format {
        case .png: L("Sem perda, abre em qualquer lugar", "Lossless, opens anywhere")
        case .jpeg: L("Arquivo menor, com alguma perda", "Smaller file, some loss")
        case .heic: L("O menor, mas nem todo app abre", "The smallest, but not every app opens it")
        }
    }

    private func qualityDetail(_ quality: AppSettings.Capture.Quality) -> String {
        switch quality {
        case .high: L("Texto nítido, arquivo maior", "Sharp text, bigger file")
        case .balanced: L("Boa para enviar", "Good for sending")
        case .small: L("Para vídeos longos", "For long videos")
        }
    }
}

nonisolated enum FrameRates {
    /// The usual rates, plus the one in use when it is another.
    static func options(current: Int) -> [NOption<Int>] {
        Set([24, 30, 60, current]).sorted().map { NOption($0, "\($0)") }
    }
}
