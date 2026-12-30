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
                track
            }
        } surface: { label, state in
            label
                .frame(minWidth: NTheme.minimumTarget, minHeight: NTheme.minimumTarget)
                .contentShape(Rectangle())
                .brightness(state.isPressed ? -0.08 : state.isHovered ? 0.05 : 0)
                .focusRing(state.isFocused && showsTitle, in: RoundedRectangle(cornerRadius: NTheme.Radius.small))
                .focusRing(state.isFocused && !showsTitle, in: Capsule())
                .opacity(isEnabled ? 1 : 0.4)
        }
        .accessibilityRepresentation {
            Toggle(isOn: $isOn) { Text([title, detail].compactMap(\.self).joined(separator: ". ")) }
        }
    }

    private var track: some View {
        Capsule()
            .fill(isOn ? NTheme.accent : NTheme.textPrimary.opacity(0.18))
            .frame(width: 36, height: 21)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(.white).padding(2.5)
            }
            .nAnimation(.control, value: isOn)
    }
}

/// Title and explanation used on the left of settings.
struct SettingText: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(NTheme.Fonts.body).foregroundStyle(NTheme.textPrimary)
            if let detail {
                Text(detail).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
