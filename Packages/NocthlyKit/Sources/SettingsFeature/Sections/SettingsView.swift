import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The settings: names on the left, what the chosen one has on the right, and a search that goes straight to a line.
struct SettingsView: View {
    @Bindable var model: SettingsModel
    let section: SettingsSection

    var body: some View {
        let isRoot = model.page == .sections
        NScreen(
            model.notch, title: isRoot ? L("Ajustes", "Settings") : nil,
            back: isRoot ? nil : NBack(SettingsSection.privacy.title) { model.show(.sections) }
        ) {
            if isRoot {
                NSearchField(
                    L("Buscar ajuste", "Find a setting"), text: $model.query, collapses: true,
                    onMove: { model.pick($0) }, onSubmit: { model.openPicked() }
                )
            }
        } content: {
            NPages(model.page, depth: isRoot ? 0 : 1) { page in
                switch page {
                case .sections: SettingsBody(model: model, section: section)
                case .licences: LicencesPage(system: model.services.system, file: model.licencesFile)
                }
            }
            .padding(.top, NTheme.Space.s)
        }
        .environment(\.soughtSetting, model.sought)
        .nToast($model.toast)
        // Another screen can lead straight to a section while the licences are open.
        .onChange(of: section) { model.show(.sections) }
    }
}

private struct SettingsBody: View {
    let model: SettingsModel
    let section: SettingsSection
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            SectionNames(selection: model.isSearching ? nil : section, model: model)
                .frame(width: 136)
                .padding(.leading, NTheme.Space.inset)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 0) {
                if let problem = model.settings.saveProblem {
                    // Said in every section: without it, a choice that will be lost looks like any other.
                    ProblemText(L("As mudanças só valem até fechar o app. \(problem)", "Changes only last until the app closes. \(problem)"))
                        .padding(.leading, SettingsPage<EmptyView>.bleed)
                        .padding(.trailing, NTheme.Space.inset)
                        .padding(.vertical, NTheme.Space.xs)
                }
                ZStack(alignment: .topLeading) {
                    if model.isSearching {
                        SearchResults(model: model).transition(.opacity)
                    } else {
                        page
                            .id(section)
                            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .nAnimation(.control, value: model.settings.saveProblem)
        .nAnimation(.page, value: section)
        .nAnimation(.control, value: model.isSearching)
    }

    @ViewBuilder
    private var page: some View {
        switch section {
        case .general: GeneralSection(model: model)
        case .appearance: AppearanceSection(settings: model.settings)
        case .ai: AISection(model: model)
        case .storage: StorageSection(model: model)
        case .meetings: MeetingsSection(model: model)
        case .capture: CaptureSection(model: model)
        case .notes: NotesSection(model: model)
        case .clipboard: ClipboardSection(model: model)
        case .player: PlayerSection(model: model)
        case .privacy: PrivacySection(model: model)
        }
    }
}

/// The names of the sections. The up and down arrows go from one to another; Tab goes on to the content.
private struct SectionNames: View {
    let selection: SettingsSection?
    let model: SettingsModel
    @Namespace private var namespace
    @FocusState private var isFocused: Bool
    @Environment(\.nHasKeyboard) private var hasKeyboard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(SettingsSection.allCases, id: \.self) { section in
                SectionName(section: section, isSelected: section == selection, isLit: isFocused && hasKeyboard, namespace: namespace) {
                    model.open(section)
                }
            }
        }
        .nAnimation(.control, value: selection)
        .focusable(true, interactions: .edit)
        .focused($isFocused)
        .focusEffectDisabled()
        // Only matters while the panel has the keyboard, which it does not ask for here.
        .task { isFocused = true }
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            guard let selection else { return .ignored }
            model.move(press.key == .upArrow ? -1 : 1, from: selection)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Seções dos ajustes", "Settings sections"))
    }
}

private struct SectionName: View {
    let section: SettingsSection
    let isSelected: Bool
    /// The arrows move this list now.
    let isLit: Bool
    let namespace: Namespace.ID
    let action: @MainActor () -> Void

    var body: some View {
        SurfaceButton(isSelected: isSelected, action: action) { isHovered in
            Text(section.title)
                .nText(isSelected ? .title : .reading, isSelected || isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .overlay(alignment: .leading) {
                    if isSelected {
                        Capsule()
                            .fill(NTheme.textPrimary.opacity(isLit ? 1 : 0.6))
                            .frame(width: 2, height: 14)
                            .matchedGeometryEffect(id: "mark", in: namespace)
                            .offset(x: -NTheme.Space.m)
                    }
                }
        }
        .focusable(false)
    }
}

/// What was found, whatever the section. The first one is ready for Return.
private struct SearchResults: View {
    let model: SettingsModel

    var body: some View {
        let found = model.found
        if found.isEmpty {
            Text(L("Nada com esse nome", "Nothing by that name"))
                .nText(.body, NTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.leading, SettingsPage<EmptyView>.bleed)
        } else {
            SettingsPage {
                VStack(spacing: 0) {
                    ForEach(Array(found.enumerated()), id: \.element) { index, id in
                        NRow(id.title, isSelected: index == model.picked) {
                            model.seek(id)
                        } trailing: {
                            Text(id.section.title)
                        }
                    }
                }
            }
            .nAnimation(.control, value: found)
        }
    }
}
