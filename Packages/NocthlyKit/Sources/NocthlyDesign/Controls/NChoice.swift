import SwiftUI

/// Choosing by looking: each option is a small picture of what it does.
public struct NChoice<Value: Hashable, Picture: View>: View {
    private let options: [NOption<Value>]
    @Binding private var selection: Value
    private let label: String
    private let picture: (Value) -> Picture
    @Environment(\.isEnabled) private var isEnabled

    /// - Parameters:
    ///   - label: what is being chosen, for VoiceOver.
    ///   - picture: drawn with rounded corners, in the size it asks for.
    public init(
        _ options: [NOption<Value>], selection: Binding<Value>, label: String, @ViewBuilder picture: @escaping (Value) -> Picture
    ) {
        self.options = options
        _selection = selection
        self.label = label
        self.picture = picture
    }

    public var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.xl) {
            ForEach(options) { option in item(option) }
        }
        .opacity(isEnabled ? 1 : 0.38)
        .nAnimation(.control, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func item(_ option: NOption<Value>) -> some View {
        let isSelected = option.value == selection
        let shape = RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous)
        return StatefulButton {
            selection = option.value
        } label: {
            VStack(spacing: NTheme.Space.s + 2) {
                picture(option.value)
                    .clipShape(shape)
                    // A black picture on the black panel would have no edge.
                    .overlay { shape.strokeBorder(NTheme.line) }
                    .overlay {
                        shape.stroke(NTheme.textPrimary, lineWidth: 1.5).padding(-3.5)
                            .opacity(isSelected ? 1 : 0)
                            .scaleEffect(isSelected ? 1 : 0.96)
                    }
                    .accessibilityHidden(true)
                Text(option.title).nText(isSelected ? .label : .body, isSelected ? NTheme.textPrimary : NTheme.textSecondary)
            }
        } surface: { content, state in
            content
                .opacity(option.isEnabled ? state.isPressed ? 0.8 : 1 : 0.38)
                .focusRing(state.isFocused, in: shape)
                .contentShape(Rectangle())
        }
        .disabled(!option.isEnabled)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
