import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What makes the assistant know the person, in five parts. Only one is on screen at a time.
struct AssistantSection: View {
    @Bindable var model: SettingsModel

    private var personal: PersonalModel { model.personal }

    var body: some View {
        @Bindable var personal = model.personal
        let parts = personal.parts
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            NSegmented(
                parts.map { NOption($0, PersonalWords.title(of: $0)) }, selection: $personal.part,
                label: L("Partes do assistente", "Parts of the assistant"), fillsWidth: true
            )
            .padding(.leading, SettingsPage<EmptyView>.bleed)
            .padding(.trailing, NTheme.Space.inset)
            .padding(.top, NTheme.Space.xs)
            ZStack(alignment: .topLeading) {
                part.id(personal.part).transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .nAnimation(.page, value: personal.part)
        .modifier(FolderPicking(model: model))
    }

    @ViewBuilder private var part: some View {
        switch personal.part {
        case .preferences: PreferencesPart(model: model)
        case .skills: SkillsPart(model: model, personal: personal)
        case .knowledge: KnowledgePart(model: model, personal: personal)
        case .glossary: GlossaryPart(model: model, personal: personal)
        case .memory: MemoryPart(model: model, personal: personal)
        }
    }
}

// MARK: - Preferences

private struct PreferencesPart: View {
    @Bindable var model: SettingsModel

    private var hasName: Bool { !model.settings.settings.general.userName.allSatisfy(\.isWhitespace) }

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage {
            // Each field has a line of its own already.
            VStack(spacing: 0) {
                identity($settings.settings.general)
                HStack(spacing: NTheme.Space.xl) {
                    name(of: .role)
                    DraftField(L("Cuido do produto de um app de saúde", "I run the product of a health app"), text: $settings.settings.assistant.role)
                        .accessibilityLabel(SettingID.role.title)
                }
                .settingsLine()
                .setting(.role)
            }
            SettingsGroup(L("Como ele responde", "How it answers")) {
                SettingsRow(SettingID.tone.title) {
                    NSegmented(
                        AppSettings.Assistant.Tone.allCases.map { NOption($0, PersonalWords.name(of: $0)) },
                        selection: $settings.settings.assistant.tone, label: SettingID.tone.title
                    )
                }
                .setting(.tone)
                SettingsRow(L("Tamanho", "Length")) {
                    NSegmented(
                        PersonalWords.lengths.map { NOption($0, PersonalWords.name(of: $0)) },
                        selection: $settings.settings.assistant.length, label: SettingID.answerLength.title
                    )
                }
                .setting(.answerLength)
                AnswerExample(tone: settings.settings.assistant.tone, length: settings.settings.assistant.length)
                SettingsRow(L("Idioma", "Language")) {
                    NPicker(
                        PersonalWords.languages(current: settings.settings.assistant.language).map { NOption($0.code, $0.name) },
                        selection: $settings.settings.assistant.language, label: SettingID.answerLanguage.title
                    )
                }
                .setting(.answerLanguage)
                instructions($settings.settings.ai.instructions)
            }
        }
        .nAnimation(.control, value: hasName)
    }

    private func identity(_ general: Binding<AppSettings.General>) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(spacing: NTheme.Space.xl) {
                name(of: .name)
                DraftField(L("Seu nome", "Your name"), text: general.userName).accessibilityLabel(L("Seu nome", "Your name"))
            }
            if hasName { AliasEditor(aliases: general.userAliases, name: general.wrappedValue.userName).transition(.opacity) }
        }
        .settingsLine()
        .setting(.name)
    }

    /// As wide as the longest of the two, so that the fields begin together.
    private func name(of setting: SettingID) -> some View {
        ZStack(alignment: .leading) {
            ForEach([SettingID.name, .role], id: \.self) { Text($0.title).nText(.body).lineLimit(1).hidden() }
            Text(setting.title).nText(.body, NTheme.textPrimary).lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(setting.title)
    }

    private func instructions(_ text: Binding<String>) -> some View {
        let written = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return SettingsFoldRow(
            title: SettingID.instructions.title, value: written.isEmpty ? nil : String(written.prefix(40)),
            isOpen: $model.unfolded[isOpen: .instructions]
        ) {
            DraftArea(L("Comece pela conclusão. Valores sempre em reais.", "Start with the conclusion. Amounts always in dollars."), text: text, lines: 2...6)
                .padding(.vertical, NTheme.Space.s)
        }
        .setting(.instructions)
    }
}

/// The same answer in the chosen tone and length. It only changes when one of them does.
private struct AnswerExample: View {
    let tone: AppSettings.Assistant.Tone
    let length: AppSettings.Assistant.Length

    var body: some View {
        let example = PersonalWords.example(tone, length)
        VStack(alignment: .leading, spacing: 3) {
            Text(L("Exemplo", "Example") + "  ·  " + PersonalWords.question).nText(.caption, NTheme.textTertiary)
            Text(example)
                .nText(.body, NTheme.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .id(example)
                .transition(.opacity)
        }
        .padding(.vertical, NTheme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nAnimation(.control, value: example)
        .accessibilityElement(children: .combine)
    }
}
