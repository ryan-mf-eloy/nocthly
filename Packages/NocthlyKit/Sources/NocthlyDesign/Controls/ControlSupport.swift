import SwiftUI

/// One choice in `NSegmented`, `NPill` and `NPicker`.
public nonisolated struct NOption<Value: Hashable>: Identifiable {
    public var value: Value
    public var title: String
    /// SF Symbol name.
    public var symbol: String?
    /// Catalog id of a service or a `BackendID` whose mark is shown instead of a symbol.
    public var service: String?
    /// Second line, shown in menus only.
    public var detail: String?
    public var isEnabled: Bool
    /// A small dot that says something new is waiting.
    public var hasBadge: Bool
    public var id: Value { value }

    public init(
        _ value: Value, _ title: String, symbol: String? = nil, service: String? = nil, detail: String? = nil,
        isEnabled: Bool = true, hasBadge: Bool = false
    ) {
        self.value = value
        self.title = title
        self.symbol = symbol
        self.service = service
        self.detail = detail
        self.isEnabled = isEnabled
        self.hasBadge = hasBadge
    }
}

nonisolated extension NOption: Sendable where Value: Sendable {}

/// Moving a selection with the keyboard.
nonisolated enum SelectionMath {
    /// The next enabled position in a direction, or `nil` when there is none.
    static func next(from index: Int?, by step: Int, enabled: [Bool], wraps: Bool) -> Int? {
        guard !enabled.isEmpty, step != 0 else { return nil }
        var position = index ?? (step > 0 ? -1 : enabled.count)
        for _ in enabled.indices {
            position += step
            if !enabled.indices.contains(position) {
                guard wraps else { return nil }
                position = step > 0 ? 0 : enabled.count - 1
            }
            if enabled[position] { return position }
        }
        return nil
    }
}

/// How a control is being touched right now.
nonisolated struct ControlState: Hashable, Sendable {
    var isHovered = false
    var isPressed = false
    var isFocused = false
}

private nonisolated struct ForcedStateKey: EnvironmentKey {
    static let defaultValue: ControlState? = nil
}

nonisolated extension EnvironmentValues {
    /// Freezes controls in a state. Only the design scenes use it.
    var nForcedState: ControlState? {
        get { self[ForcedStateKey.self] }
        set { self[ForcedStateKey.self] = newValue }
    }
}

/// Reads hover, keyboard focus and press for a `Button`, and hands them to the drawing closure.
struct StatefulButtonStyle<Surface: View>: ButtonStyle {
    let isFocused: Bool
    @ViewBuilder let surface: (AnyView, ControlState) -> Surface

    func makeBody(configuration: Configuration) -> some View {
        StatefulSurface(
            label: AnyView(configuration.label), isPressed: configuration.isPressed, isFocused: isFocused, surface: surface
        )
    }
}

private struct StatefulSurface<Surface: View>: View {
    @Environment(\.nForcedState) private var forced
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    let label: AnyView
    let isPressed: Bool
    let isFocused: Bool
    let surface: (AnyView, ControlState) -> Surface

    var body: some View {
        surface(label, forced ?? ControlState(isHovered: isHovered && isEnabled, isPressed: isPressed, isFocused: isFocused))
            .onHover { isHovered = $0 }
    }
}

/// A `Button` with Nocthly's states. Every clickable thing in the module is built on it.
struct StatefulButton<Label: View, Surface: View>: View {
    @FocusState private var isFocused: Bool
    let action: @MainActor () -> Void
    @ViewBuilder let label: () -> Label
    @ViewBuilder let surface: (AnyView, ControlState) -> Surface

    init(
        action: @escaping @MainActor () -> Void,
        @ViewBuilder label: @escaping () -> Label,
        @ViewBuilder surface: @escaping (AnyView, ControlState) -> Surface
    ) {
        self.action = action
        self.label = label
        self.surface = surface
    }

    var body: some View {
        Button(action: action, label: label)
            .buttonStyle(StatefulButtonStyle(isFocused: isFocused, surface: surface))
            .focused($isFocused)
            .focusEffectDisabled()
    }
}

extension View {
    /// The keyboard focus ring, for a control of your own. Never drawn while the keyboard is with the app in front: it
    /// would promise that Return works here.
    public func focusRing(_ isVisible: Bool, in shape: some InsettableShape) -> some View {
        modifier(FocusRing(isVisible: isVisible, shape: shape))
    }
}

private struct FocusRing<Outline: InsettableShape>: ViewModifier {
    @Environment(\.nHasKeyboard) private var hasKeyboard
    let isVisible: Bool
    let shape: Outline

    func body(content: Content) -> some View {
        content.overlay {
            if isVisible, hasKeyboard {
                shape.stroke(NTheme.textPrimary.opacity(0.7), lineWidth: 1.5).padding(-2.5).allowsHitTesting(false)
            }
        }
    }
}
