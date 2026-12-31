import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Where a folder is, as a path to follow with the eyes, and the ways to see it and to change it.
struct FolderLine: View {
    let url: URL
    /// Of the drive the folder is in.
    let root: URL?
    let onChoose: @MainActor () -> Void
    let onReveal: @MainActor (URL) -> Void
    /// Goes back to the folder the app comes with. `nil` when this is it.
    var onReset: (@MainActor () -> Void)?

    var body: some View {
        HStack(spacing: NTheme.Space.xs) {
            HStack(spacing: NTheme.Space.s) {
                Image(systemName: "folder").font(NTheme.Fonts.symbol(12)).accessibilityHidden(true)
                Text(path).lineLimit(1).truncationMode(.head).contentTransition(.opacity)
            }
            .nText(.body, NTheme.textSecondary)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(FolderText.path(url))
            Spacer(minLength: NTheme.Space.s)
            if let onReset {
                NIconButton("arrow.uturn.backward", label: L("Voltar à pasta padrão", "Back to the usual folder"), action: onReset)
                    .transition(.opacity)
            }
            NIconButton("arrow.up.forward.app", label: L("Mostrar no Finder", "Show in Finder")) { onReveal(url) }
            NButton(L("Trocar pasta", "Change folder"), kind: .ghost, size: .small, action: onChoose)
                // The words, not the edge of the button, line up with the controls below.
                .padding(.trailing, -NTheme.Space.s)
        }
        .frame(minHeight: NTheme.Space.row)
        .nAnimation(.control, value: url)
    }

    private var path: AttributedString {
        let names = FolderText.crumbs(url, from: root)
        var text = AttributedString()
        for (index, name) in names.enumerated() {
            if index > 0 {
                var separator = AttributedString("  ›  ")
                separator.foregroundColor = NTheme.textTertiary
                text += separator
            }
            var part = AttributedString(name)
            if index == names.count - 1 { part.foregroundColor = NTheme.textPrimary }
            text += part
        }
        return text
    }
}

/// Warns before a window of macOS, which screen sharing shows, opens during a call.
struct FolderPicking: ViewModifier {
    @Bindable var model: SettingsModel

    func body(content: Content) -> some View {
        let target = model.folderWaiting
        content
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
