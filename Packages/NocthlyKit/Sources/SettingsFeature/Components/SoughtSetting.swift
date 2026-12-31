import NocthlyDesign
import SwiftUI

private nonisolated struct SoughtSettingKey: EnvironmentKey {
    static let defaultValue: SettingID? = nil
}

nonisolated extension EnvironmentValues {
    /// The setting that search has just led to.
    var soughtSetting: SettingID? {
        get { self[SoughtSettingKey.self] }
        set { self[SoughtSettingKey.self] = newValue }
    }
}

extension View {
    /// Lets search scroll to this row and light it up for a moment.
    func setting(_ id: SettingID) -> some View { modifier(SettingPlace(setting: id)) }
}

private struct SettingPlace: ViewModifier {
    @Environment(\.soughtSetting) private var sought
    let setting: SettingID

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous)
                    .fill(NTheme.textPrimary.opacity(sought == setting ? 0.14 : 0))
                    .padding(.horizontal, -NTheme.Space.m)
                    .nAnimation(.page, value: sought)
            }
            .id(setting)
    }
}
