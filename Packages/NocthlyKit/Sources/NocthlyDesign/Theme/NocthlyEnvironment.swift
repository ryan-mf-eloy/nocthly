import SwiftUI

private nonisolated struct ReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

nonisolated extension EnvironmentValues {
    /// True when the system or the app asks for less motion. Set by `nocthlyEnvironment(reducesMotion:)`.
    public var nocthlyReduceMotion: Bool {
        get { self[ReduceMotionKey.self] }
        set { self[ReduceMotionKey.self] = newValue }
    }
}

extension View {
    /// Everything a Nocthly window needs around its content: dark scheme, fonts, motion preference and the
    /// layer where menus, confirmations and toasts are drawn. Apply it once, inside the notch shape.
    /// - Parameter reducesMotion: the app's own setting; the system's setting is added to it.
    public func nocthlyEnvironment(reducesMotion: Bool = false) -> some View {
        modifier(NocthlyEnvironment(reducesMotion: reducesMotion))
    }
}

private struct NocthlyEnvironment: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let reducesMotion: Bool

    func body(content: Content) -> some View {
        content
            .font(NTheme.Fonts.body)
            .foregroundStyle(NTheme.textPrimary)
            .tint(NTheme.accent)
            .nPanelHost()
            .environment(\.nocthlyReduceMotion, systemReduceMotion || reducesMotion)
            .environment(\.colorScheme, .dark)
    }
}
