import NocthlyCore
import NocthlyDesign
import SwiftUI

struct CaptureSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage {
            screenshots($settings.settings.capture)
            recordings($settings.settings.capture)
            SettingsLines {
                more($settings.settings.capture)
                folder
            }
        }
        .modifier(FolderPicking(model: model))
    }

    private func screenshots(_ capture: Binding<AppSettings.Capture>) -> some View {
        SettingsGroup(L("Capturas de tela", "Screenshots")) {
            SettingsRow(SettingID.imageFormat.title, detail: formatDetail(capture.wrappedValue.imageFormat)) {
                NSegmented(
                    [NOption(.png, "PNG"), NOption(.jpeg, "JPEG"), NOption(.heic, "HEIC")],
                    selection: capture.imageFormat, label: SettingID.imageFormat.title
                )
            }
            .setting(.imageFormat)
            NToggle(SettingID.opensEditor.title, isOn: capture.opensEditor).settingsLine().setting(.opensEditor)
            NToggle(SettingID.copies.title, isOn: capture.copiesToClipboard).settingsLine().setting(.copies)
        }
    }

    private func recordings(_ capture: Binding<AppSettings.Capture>) -> some View {
        SettingsGroup(L("Gravações", "Recordings")) {
            SettingsRow(SettingID.quality.title, detail: qualityDetail(capture.wrappedValue.recordingQuality)) {
                NSegmented(
                    [NOption(.high, L("Alta", "High")), NOption(.balanced, L("Média", "Medium")), NOption(.small, L("Leve", "Light"))],
                    selection: capture.recordingQuality, label: SettingID.quality.title
                )
            }
            .setting(.quality)
            NToggle(SettingID.systemSound.title, isOn: capture.recordsSystemAudio).settingsLine().setting(.systemSound)
            NToggle(SettingID.microphone.title, isOn: capture.recordsMicrophone).settingsLine().setting(.microphone)
        }
    }

    private func more(_ capture: Binding<AppSettings.Capture>) -> some View {
        SettingsFoldRow(title: L("Mais", "More"), isOpen: $model.unfolded[isOpen: .recordings]) {
            SettingsRow(SettingID.frameRate.title) {
                NSegmented(
                    FrameRates.options(current: capture.wrappedValue.framesPerSecond), selection: capture.framesPerSecond,
                    label: SettingID.frameRate.title
                )
            }
            .setting(.frameRate)
            NToggle(SettingID.screenshotPointer.title, isOn: capture.showsCursorInScreenshots).settingsLine().setting(.screenshotPointer)
            NToggle(SettingID.recordingPointer.title, isOn: capture.showsCursorInRecordings).settingsLine().setting(.recordingPointer)
        }
    }

    private var folder: some View {
        let settings = model.settings.settings
        let isOwn = settings.capture.folder != nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(SettingID.captureFolder.title).nText(.body, NTheme.textPrimary)
                Spacer(minLength: NTheme.Space.s)
                if isOwn {
                    LinkButton(L("Usar a pasta geral", "Use the general folder"), isExternal: false) { model.capturesInGeneralFolder = true }
                        .transition(.opacity)
                }
            }
            if let folder = settings.folder(for: .captures) {
                FolderLine(
                    url: folder, root: isOwn ? nil : model.storage.chosen?.root, onChoose: { model.chooseFolder(for: .captures) },
                    onReveal: { model.services.system.revealInFinder($0) }
                )
            }
        }
        .settingsLine()
        .nAnimation(.control, value: isOwn)
        .task { await model.storage.load() }
        .setting(.captureFolder)
    }

    private func formatDetail(_ format: AppSettings.Capture.ImageFormat) -> String {
        switch format {
        case .png: L("Sem perda", "Lossless")
        case .jpeg: L("Arquivo menor", "Smaller file")
        case .heic: L("O menor, mas nem todo app abre", "The smallest, but not every app opens it")
        }
    }

    private func qualityDetail(_ quality: AppSettings.Capture.Quality) -> String {
        switch quality {
        case .high: L("Texto nítido", "Sharp text")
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
