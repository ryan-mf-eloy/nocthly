import NocthlyDesign
import SwiftUI

/// How a button is being touched.
nonisolated struct Touch: Hashable, Sendable {
    var isHovered = false
    var isPressed = false
}

/// A button that is drawn from how it is touched, so that each can answer in its own way. Give it a name for VoiceOver.
struct TouchButton<Outline: InsettableShape, Surface: View>: View {
    @FocusState private var isFocused: Bool
    private let outline: Outline
    private let action: @MainActor () -> Void
    private let surface: (Touch) -> Surface

    /// - Parameter outline: where it can be clicked, and the ring of the keyboard.
    init(in outline: Outline, action: @escaping @MainActor () -> Void, @ViewBuilder surface: @escaping (Touch) -> Surface) {
        self.outline = outline
        self.action = action
        self.surface = surface
    }

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(TouchStyle(outline: outline, isFocused: isFocused, surface: surface))
            .focused($isFocused)
            .focusEffectDisabled()
    }
}

private struct TouchStyle<Outline: InsettableShape, Surface: View>: ButtonStyle {
    let outline: Outline
    let isFocused: Bool
    let surface: (Touch) -> Surface

    func makeBody(configuration: Configuration) -> some View {
        TouchSurface(outline: outline, isPressed: configuration.isPressed, isFocused: isFocused, surface: surface)
    }
}

private struct TouchSurface<Outline: InsettableShape, Surface: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    let outline: Outline
    let isPressed: Bool
    let isFocused: Bool
    let surface: (Touch) -> Surface

    var body: some View {
        surface(Touch(isHovered: isHovered && isEnabled, isPressed: isPressed))
            .focusRing(isFocused, in: outline)
            .contentShape(outline)
            .onHover { isHovered = $0 }
    }
}
