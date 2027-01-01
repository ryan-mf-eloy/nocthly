import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What the person taught the assistant to do. A click changes one, and the switch says whether it counts.
struct SkillsPart: View {
    let model: SettingsModel
    @Bindable var personal: PersonalModel
    @State private var isTargeted = false

    var body: some View {
        Group {
            if personal.writingSkill != nil { SkillPage(model: model, personal: personal).transition(.opacity) } else { list.transition(.opacity) }
        }
        .nAnimation(.control, value: personal.writingSkill != nil)
        .task { await personal.followSkills() }
    }

    private var list: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                HStack(spacing: NTheme.Space.s) {
                    NButton(L("Escrever", "Write"), symbol: "pencil", size: .small) {
                        personal.writeSkill()
                        model.notch.write(in: .settings(.assistant))
                    }
                    NButton(L("Pasta", "Folder"), symbol: "folder", size: .small) { model.chooseFolder(for: .skill) }
                    NButton(L("Arquivo", "File"), symbol: "doc", size: .small) { model.chooseFolder(for: .skillFile) }
                    Spacer(minLength: 0)
                }
                if let skills = personal.skills {
                    let own = skills.filter { $0.place == .own }, found = skills.filter { $0.place != .own }
                    if own.isEmpty {
                        NEmptyState(
                            L("Ensine o seu jeito de fazer", "Teach it how you do things"),
                            message: L("Um relatório, uma ata, uma resposta a cliente. O assistente usa a skill certa na hora certa.",
                                       "A report, minutes, a reply to a customer. The assistant uses the right skill at the right time."),
                            symbol: "wand.and.stars"
                        )
                    } else {
                        SettingsLines { ForEach(own) { row($0) } }
                    }
                    if !found.isEmpty {
                        SettingsGroup(L("De outros apps deste Mac", "From other apps on this Mac")) { ForEach(found) { row($0) } }
                    }
                }
            }
            .setting(.skills)
            .nAnimation(.control, value: personal.skills)
        }
        .background {
            RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous)
                .fill(NTheme.textPrimary.opacity(isTargeted ? 0.07 : 0))
                .padding(.trailing, NTheme.Space.m)
        }
        .nAnimation(.control, value: isTargeted)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            Task { await personal.addSkills(files) }
            return !files.isEmpty
        } isTargeted: { isTargeted = $0 }
    }

    private func row(_ skill: Skill) -> some View {
        HStack(spacing: NTheme.Space.s) {
            NRow(skill.displayName, subtitle: skill.about) {
                open(skill)
            } actions: {
                if skill.place == .own {
                    NIconButton("trash", label: L("Remover", "Remove")) { Task { await personal.remove(skill) } }
                }
                NIconButton("folder", label: L("Mostrar no Finder", "Show in Finder")) { model.services.system.revealInFinder(skill.folder) }
            }
            NToggle(label: skill.displayName, isOn: isOn(skill))
        }
    }

    /// One of another app is changed there.
    private func open(_ skill: Skill) {
        guard skill.place == .own else { return model.services.system.revealInFinder(skill.folder) }
        Task {
            await personal.edit(skill)
            model.notch.write(in: .settings(.assistant))
        }
    }

    private func isOn(_ skill: Skill) -> Binding<Bool> {
        Binding {
            model.settings.settings.assistant.skills[skill.id] ?? (skill.place == .own)
        } set: {
            model.settings.settings.assistant.skills[skill.id] = $0
        }
    }
}

/// A skill being written: when to use it, and what to do then.
private struct SkillPage: View {
    let model: SettingsModel
    @Bindable var personal: PersonalModel

    var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: NTheme.Space.m) {
                NTextField(L("Nome: Relatório de status", "Name: Status report"), text: $personal.writingSkill.orEmpty.text.title)
                    .accessibilityLabel(L("Nome", "Name"))
                NTextField(
                    L("Quando usar: para contar à diretoria como vai um projeto", "When to use it: for telling the board how a project is going"),
                    text: $personal.writingSkill.orEmpty.text.about
                )
                .accessibilityLabel(L("Quando usar", "When to use it"))
                NTextArea(
                    L("O que fazer, passo a passo", "What to do, step by step"), text: $personal.writingSkill.orEmpty.text.instructions, lines: 7...7,
                    autofocus: true
                )
                HStack(spacing: NTheme.Space.s) {
                    if let count = personal.writingSkill?.text.files.count, count > 0 {
                        Text(count == 1 ? L("1 arquivo junto", "1 file with it") : L("\(count) arquivos junto", "\(count) files with it"))
                            .nText(.caption, NTheme.textSecondary)
                    }
                    Spacer(minLength: 0)
                    NButton(L("Cancelar", "Cancel"), kind: .ghost, size: .small) {
                        personal.writingSkill = nil
                        model.notch.returnKeyboard()
                    }
                    NButton(L("Guardar", "Save"), kind: .primary, size: .small) {
                        personal.keepSkill()
                        model.notch.returnKeyboard()
                    }
                    .disabled(personal.writingSkill?.isComplete != true)
                }
            }
        }
        .onDisappear { personal.keepSkill() }
    }
}

private extension Optional where Wrapped == PersonalModel.SkillWriting {
    /// For the fields, which are only there while there is something to write in.
    var orEmpty: PersonalModel.SkillWriting {
        get { self ?? PersonalModel.SkillWriting() }
        set { if self != nil { self = newValue } }
    }
}
