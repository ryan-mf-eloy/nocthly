import NocthlyCore
import SwiftUI

/// The calendars of an account, each by its name and a notch in its colour. A click shows one, or hides it.
public struct NCalendarPicker: View {
    private let calendars: [CalendarAccount.Item]
    private let hidden: Set<String>
    private let onToggle: @MainActor (CalendarAccount.Item) -> Void

    public init(_ calendars: [CalendarAccount.Item], hidden: Set<String>, onToggle: @escaping @MainActor (CalendarAccount.Item) -> Void) {
        self.calendars = calendars
        self.hidden = hidden
        self.onToggle = onToggle
    }

    public var body: some View {
        Wrap(spacing: NTheme.Space.l, lineSpacing: 0) {
            ForEach(calendars) { calendar in
                CalendarSwitch(calendar: calendar, isShown: !hidden.contains(calendar.id)) { onToggle(calendar) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CalendarSwitch: View {
    let calendar: CalendarAccount.Item
    let isShown: Bool
    let action: @MainActor () -> Void

    var body: some View {
        StatefulButton(action: action) {
            HStack(spacing: 7) {
                mark.frame(width: 16, height: 16)
                Text(calendar.name).nText(.body).lineLimit(1).truncationMode(.middle)
            }
            .frame(height: NTheme.minimumTarget)
        } surface: { label, state in
            label
                .foregroundStyle(state.isHovered ? NTheme.textPrimary : isShown ? NTheme.textPrimary.opacity(0.85) : NTheme.textTertiary)
                .contentShape(Rectangle())
                .focusRing(state.isFocused, in: RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
                .nAnimation(.press, value: state)
        }
        .nAnimation(.control, value: isShown)
        .accessibilityLabel(calendar.name)
        .accessibilityValue(isShown ? L("Aparece na agenda", "Shown in the agenda") : L("Escondida", "Hidden"))
        .accessibilityAddTraits(isShown ? [.isToggle, .isSelected] : .isToggle)
    }

    /// Hanging from the line as its events do. Hidden, only its outline is left.
    private var mark: some View {
        let color = Color.readable(hex: calendar.colorHex)
        let notch = NotchShape(topRadius: 2, bottomRadius: 4.5)
        return ZStack(alignment: .top) {
            Capsule().fill(isShown ? color : NTheme.textTertiary).frame(height: 1.5)
            notch.stroke(NTheme.textTertiary, lineWidth: 1).frame(height: 11).opacity(isShown ? 0 : 1)
            notch.fill(color).frame(height: 11).scaleEffect(y: isShown ? 1 : 0, anchor: .top)
        }
        .padding(.top, 2.5)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
    }
}
