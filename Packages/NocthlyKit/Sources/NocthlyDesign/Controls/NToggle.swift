import NocthlyCore
import SwiftUI

/// An on/off switch, with its text on the left when it has one.
public struct NToggle: View {
    @Binding private var isOn: Bool
    private let title: String
    private let detail: String?
    private let showsTitle: Bool
    @Environment(\.isEnabled) private var isEnabled

    /// A whole row: title, optional explanation and the switch at the right edge. All of it is clickable.
    public init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        showsTitle = true
        _isOn = isOn
    }

    /// Just the switch. `label` is spoken by VoiceOver.
    public init(label: String, isOn: Binding<Bool>) {
        title = label
        detail = nil
        showsTitle = false
        _isOn = isOn
    }

    public var body: some View {
        StatefulButton {
            isOn.toggle()
        } label: {
            HStack(spacing: NTheme.Space.m) {
                if showsTitle {
                    SettingText(title: title, detail: detail)
                    Spacer(minLength: NTheme.Space.s)
                }
                Track(isOn: isOn)
            }
        } surface: { label, state in
            label
                .frame(minWidth: NTheme.minimumTarget, minHeight: NTheme.minimumTarget)
                .contentShape(Rectangle())
                .environment(\.isPressingToggle, state.isPressed)
                .rowFocusRing(state.isFocused && showsTitle, in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
                .focusRing(state.isFocused && !showsTitle, in: Capsule())
                .opacity(isEnabled ? 1 : 0.4)
        }
        .accessibilityRepresentation {
            Toggle(isOn: $isOn) { Text([title, detail].compactMap(\.self).joined(separator: ". ")) }
        }
    }

}

/// White when on, with a black knob that stretches towards where it is going while the button is held.
private struct Track: View {
    @Environment(\.isPressingToggle) private var isPressed
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(NTheme.textPrimary.opacity(isOn ? 1 : 0.17))
            .frame(width: 34, height: 20)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? NTheme.textOnLight : NTheme.textPrimary.opacity(0.75))
                    .frame(width: isPressed ? 20 : 16, height: 16)
                    .padding(2)
            }
            .nAnimation(.control, value: isOn)
            .nAnimation(.control, value: isPressed)
    }
}

private nonisolated struct PressingToggleKey: EnvironmentKey {
    static let defaultValue = false
}

private nonisolated extension EnvironmentValues {
    /// The state of the button, for the track inside its label.
    var isPressingToggle: Bool {
        get { self[PressingToggleKey.self] }
        set { self[PressingToggleKey.self] = newValue }
    }
}

/// Title and explanation used on the left of settings.
struct SettingText: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).nText(.body, NTheme.textPrimary)
            if let detail {
                Text(detail).nText(.caption, NTheme.textSecondary)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
