import NocthlyCore
import SwiftUI

/// How everything that comes from a service begins: its mark beside its name and, quietly, where in the service.
public struct NServiceHead: View {
    private let id: String?
    private let name: String
    private let place: String?
    private let target: String?
    private let action: (@MainActor () -> Void)?

    /// - Parameters:
    ///   - id: catalogue id, or `nil`.
    ///   - place: the channel, the database, the project or the day.
    ///   - action: opens it in the service. The whole head becomes a button, with an arrow under the pointer.
    public init(id: String?, name: String, place: String? = nil, action: (@MainActor () -> Void)? = nil) {
        self.init(id: id, name: name, place: place, target: nil, action: action)
    }

    /// - Parameter target: where something is about to go. In full, and as strong as the name.
    init(id: String?, name: String, place: String? = nil, target: String?, action: (@MainActor () -> Void)? = nil) {
        self.id = id
        self.name = Self.localized(name, id: id)
        self.place = place.flatMap { $0.isEmpty ? nil : $0 }
        self.target = target
        self.action = action
    }

    public var body: some View {
        if let action {
            StatefulButton(action: action) {
                words
            } surface: { label, state in
                HStack(spacing: 6) {
                    label
                    OpenArrow().opacity(state.isHovered || state.isFocused ? 1 : 0).offset(x: state.isHovered || state.isFocused ? 0 : -4)
                }
                .contentShape(Rectangle().inset(by: -5))
                .focusRing(state.isFocused, in: RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
                .nAnimation(.press, value: state)
            }
            .accessibilityLabel(spoken)
            .accessibilityHint(L("Abre no \(name)", "Opens in \(name)"))
            .accessibilityAddTraits(.isHeader)
        } else {
            words
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var words: some View {
        HStack(spacing: NTheme.Space.s) {
            ServiceIcon(id: id, name: name, size: 18).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                Text(name).nText(.label, NTheme.textPrimary.opacity(0.78)).lineLimit(1).layoutPriority(2)
                if let target {
                    Text(target).nText(.label, NTheme.textPrimary).fixedSize(horizontal: false, vertical: true).layoutPriority(1)
                }
                if let place { Text(place).nText(.caption, NTheme.textTertiary).lineLimit(1) }
            }
        }
        .frame(minHeight: 20)
    }

    private var spoken: String { [name, target, place].compactMap(\.self).joined(separator: ", ") }

    /// The names that services have in each language.
    static func localized(_ name: String, id: String?) -> String {
        id == "google-calendar" ? L("Google Agenda", "Google Calendar") : name
    }
}

/// "There is more outside", beside what opens.
struct OpenArrow: View {
    var body: some View {
        Image(systemName: "arrow.up.right")
            .font(NTheme.Fonts.symbol(9.5, weight: .medium))
            .foregroundStyle(NTheme.textSecondary)
            .accessibilityHidden(true)
    }
}
