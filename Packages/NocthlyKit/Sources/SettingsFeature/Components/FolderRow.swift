import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A folder the person chose, or the default one.
struct FolderRow: View {
    let title: String
    let url: URL?
    /// Shown while there is no folder.
    let placeholder: String
    let onChoose: @MainActor () -> Void
    let onReveal: @MainActor (URL) -> Void

    var body: some View {
        SettingsRow(title, detail: url.map { FolderText.path($0) } ?? placeholder) {
            HStack(spacing: NTheme.Space.xs) {
                if let url {
                    NIconButton("arrow.up.forward.square", label: L("Mostrar no Finder", "Show in Finder")) { onReveal(url) }
                }
                NButton(url == nil ? L("Escolher pasta", "Choose folder") : L("Trocar", "Change"), size: .small, action: onChoose)
            }
        }
    }
}

/// Warns before a window of macOS, which screen sharing shows, opens during a call. Also keeps track of the calls.
struct FolderPicking: ViewModifier {
    @Bindable var model: SettingsModel

    func body(content: Content) -> some View {
        let target = model.folderWaiting
        content
            .task { await model.calls.watch() }
            .nConfirm(
                isPresented: $model.isFolderWaiting,
                title: L("Abrir a janela de pastas agora?", "Open the folder window now?"),
                message: L("Há uma reunião em curso. A janela é do macOS e aparece para quem vê a sua tela.",
                           "There is a meeting going on. The window belongs to macOS and shows to whoever sees your screen."),
                confirmTitle: L("Abrir mesmo assim", "Open anyway")
            ) {
                if let target { model.pickFolder(for: target) }
            }
    }
}
