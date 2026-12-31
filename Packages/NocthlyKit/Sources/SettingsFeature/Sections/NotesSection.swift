import NocthlyCore
import NocthlyDesign
import SwiftUI

struct NotesSection: View {
    @Bindable var model: SettingsModel

    static let sizes: ClosedRange<Double> = 12...22

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage {
            SettingsLines {
                VStack(alignment: .leading, spacing: 0) {
                    SettingsRow(SettingID.textSize.title) {
                        HStack(spacing: NTheme.Space.m) {
                            NSlider(
                                value: $settings.settings.notes.fontSize, in: Self.sizes, step: 1, label: SettingID.textSize.title,
                                format: { "\(Int($0))" }
                            )
                            .frame(width: 180)
                            Text("\(Int(settings.settings.notes.fontSize))")
                                .font(NTheme.Fonts.number()).foregroundStyle(NTheme.textSecondary).frame(width: 18, alignment: .trailing)
                                .contentTransition(.numericText())
                                .accessibilityHidden(true)
                        }
                    }
                    NotePreview(size: settings.settings.notes.fontSize)
                }
                .setting(.textSize)
                folder
            }
        }
        .modifier(FolderPicking(model: model))
    }

    /// Without one, the notes go with everything else or stay only in Nocthly.
    private var folder: some View {
        let own = model.settings.settings.notes.mirrorFolder
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: NTheme.Space.m) {
                SettingsText(
                    SettingID.notesFolder.title,
                    detail: L("Em Markdown, como um cofre do Obsidian. Editar lá muda aqui.", "As Markdown, like an Obsidian vault. Edits there change it here.")
                )
                Spacer(minLength: NTheme.Space.s)
                if own == nil {
                    NButton(L("Escolher", "Choose"), size: .small) { model.chooseFolder(for: .notes) }.transition(.opacity)
                } else {
                    LinkButton(L("Parar de usar", "Stop using it"), isExternal: false) { model.forgetNotesFolder() }.transition(.opacity)
                }
            }
            if let own {
                FolderLine(
                    url: own, root: nil, onChoose: { model.chooseFolder(for: .notes) },
                    onReveal: { model.services.system.revealInFinder($0) }
                )
                .transition(.opacity)
            }
        }
        .settingsLine()
        .nAnimation(.control, value: own)
        .setting(.notesFolder)
    }
}

/// A line of a note, in the size it is going to have.
private struct NotePreview: View {
    let size: Double

    var body: some View {
        Text(L("Começar pela demonstração e deixar os números para o final.", "Start with the demo and leave the numbers for last."))
            .font(NTypeface.font(size))
            .foregroundStyle(NTheme.textPrimary.opacity(0.86))
            .fixedSize(horizontal: false, vertical: true)
            // As tall as two lines of the largest size, so what is below stays where it is.
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
            .nAnimation(.control, value: size)
            .accessibilityHidden(true)
    }
}
