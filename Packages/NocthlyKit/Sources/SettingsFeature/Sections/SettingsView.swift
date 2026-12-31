import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The settings: sections on the left, the current one on the right.
struct SettingsView: View {
    @Bindable var model: SettingsModel
    let section: SettingsSection
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            header
            HStack(alignment: .top, spacing: NTheme.Space.xl) {
                SettingsSidebar(selection: section) { model.open($0) }
                    .frame(width: 158)
                page
                    .id(section)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.leading, 30)
        .padding(.trailing, NTheme.Space.xxl)
        .nAnimation(.route, value: section)
        .nToast($model.toast)
    }

    /// As tall as the camera housing, which takes the middle.
    private var header: some View {
        HStack {
            Text(L("Ajustes", "Settings"))
                .font(NTheme.Fonts.title)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .padding(.leading, 10)
        .frame(height: max(model.notch.notchSize.height, 32))
        .padding(.top, NTheme.Space.xs)
    }

    @ViewBuilder
    private var page: some View {
        switch section {
        case .general: GeneralSection(model: model)
        case .appearance: AppearanceSection(settings: model.settings)
        case .ai: AISection(model: model)
        case .meetings: MeetingsSection(settings: model.settings)
        case .notes: NotesSection(model: model)
        case .capture: CaptureSection(model: model)
        case .privacy: PrivacySection(model: model)
        case .about: AboutSection(model: model)
        }
    }
}

/// The list of sections. The up and down arrows move the selection.
private struct SettingsSidebar: View {
    let selection: SettingsSection
    let onSelect: @MainActor (SettingsSection) -> Void
    @Namespace private var namespace
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 2) {
            ForEach(SettingsSection.allCases, id: \.self) { section in
                SidebarItem(section: section, isSelected: section == selection, namespace: namespace) { onSelect(section) }
            }
        }
        .nAnimation(.control, value: selection)
        .overlay {
            if isFocused {
                RoundedRectangle(cornerRadius: NTheme.Radius.control + 2, style: .continuous)
                    .stroke(NTheme.accent, lineWidth: 2).padding(-3).allowsHitTesting(false)
            }
        }
        .focusable(true, interactions: .activate)
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            move(press.key == .upArrow ? -1 : 1)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Seções dos ajustes", "Settings sections"))
    }

    private func move(_ step: Int) {
        let all = SettingsSection.allCases
        guard let index = all.firstIndex(of: selection), all.indices.contains(index + step) else { return }
        onSelect(all[index + step])
    }
}

private struct SidebarItem: View {
    let section: SettingsSection
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: @MainActor () -> Void

    var body: some View {
        SurfaceButton(isSelected: isSelected, action: action) { isHovered in
            HStack(spacing: 10) {
                Image(systemName: section.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? NTheme.accentText : NTheme.textSecondary)
                    .frame(width: 18)
                Text(section.title).font(NTheme.Fonts.label).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected || isHovered ? NTheme.textPrimary : NTheme.textSecondary)
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .background { background(isHovered) }
        }
        .focusable(false)
    }

    @ViewBuilder
    private func background(_ isHovered: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous)
        if isSelected {
            shape.fill(NTheme.surfaceActive).matchedGeometryEffect(id: "selection", in: namespace)
        } else if isHovered {
            shape.fill(NTheme.surface)
        }
    }
}
