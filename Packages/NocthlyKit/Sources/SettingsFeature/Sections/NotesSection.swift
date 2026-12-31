import NocthlyCore
import NocthlyDesign
import SwiftUI

struct NotesSection: View {
    @Bindable var model: SettingsModel

    static let sizes: ClosedRange<Double> = 12...22

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage {
            SettingsGroup(L("Texto", "Text")) {
                SettingsRow(L("Tamanho da letra", "Text size")) {
                    HStack(spacing: NTheme.Space.m) {
                        NSlider(
                            value: $settings.settings.notes.fontSize, in: Self.sizes, step: 1, label: L("Tamanho da letra", "Text size"),
                            format: { "\(Int($0))" }
                        )
                        .frame(width: 180)
                        Text("\(Int(settings.settings.notes.fontSize))")
                            .font(NTheme.Fonts.number()).foregroundStyle(NTheme.textSecondary).frame(width: 20, alignment: .trailing)
                            .accessibilityHidden(true)
                    }
                }
                NotePreview(size: settings.settings.notes.fontSize)
            }
            mirror(settings.settings.notes.mirrorFolder)
        }
        .modifier(FolderPicking(model: model))
    }

    private func mirror(_ folder: URL?) -> some View {
        SettingsGroup(
            L("Pasta espelho", "Mirror folder"),
            footer: L("Cada nota vira um arquivo Markdown. Editar o arquivo muda a nota. Serve para um cofre do Obsidian.",
                      "Each note becomes a Markdown file. Editing the file changes the note. Works with an Obsidian vault.")
        ) {
            FolderRow(
                title: L("Pasta", "Folder"), url: folder, placeholder: L("Nenhuma, as notas ficam só no Nocthly", "None, notes stay only in Nocthly"),
                onChoose: { model.chooseFolder(for: .mirror) }, onReveal: { model.services.system.revealInFinder($0) }
            )
        } trailing: {
            if folder != nil {
                NButton(L("Parar de espelhar", "Stop mirroring"), kind: .ghost, size: .small) { model.stopMirroring() }
            }
        }
    }
}

private struct NotePreview: View {
    let size: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Ideias para quinta", "Ideas for Thursday")).font(.system(size: size * 1.4, weight: .semibold))
            Text(L("Começar pela demonstração e deixar os números para o final.", "Start with the demo and leave the numbers for last."))
                .font(.system(size: size))
                .foregroundStyle(NTheme.textPrimary.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
        .padding(.horizontal, NTheme.Space.l)
        .padding(.vertical, NTheme.Space.m)
        .nAnimation(.control, value: size)
        .accessibilityHidden(true)
    }
}
