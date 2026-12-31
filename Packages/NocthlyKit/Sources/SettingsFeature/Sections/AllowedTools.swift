import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What runs without asking. A click on one makes it ask again.
struct AllowedTools: View {
    let model: SettingsModel

    var body: some View {
        let actions = model.allowedActions
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            HStack {
                Text(SettingID.allowedTools.title).nText(.body, NTheme.textPrimary)
                Spacer(minLength: NTheme.Space.s)
                if actions.isEmpty { Text(L("nada", "nothing")).nText(.caption, NTheme.textSecondary).transition(.opacity) }
            }
            .accessibilityElement(children: .combine)
            if !actions.isEmpty {
                WrapLayout(spacing: 6) {
                    ForEach(actions) { action in
                        Chip(title: action.title, label: L("\(action.title), de \(action.source). Voltar a perguntar", "\(action.title), from \(action.source). Ask again")) {
                            model.stopAllowing(action)
                        } icon: {
                            if let service = action.serviceID ?? (action.ofConnection == nil ? nil : action.source) {
                                ServiceIcon(id: service, name: action.source, size: 14)
                            }
                        }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
            }
        }
        .settingsLine()
        .nAnimation(.control, value: actions)
    }
}
