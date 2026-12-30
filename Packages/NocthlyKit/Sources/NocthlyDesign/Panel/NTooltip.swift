import SwiftUI

extension View {
    /// A hint drawn inside the panel after the pointer rests on the view. Use it instead of `.help`.
    public func nTooltip(_ text: String) -> some View {
        modifier(Tooltip(text: text))
    }
}

private struct Tooltip: ViewModifier {
    @State private var isHovered = false
    @State private var isShown = false
    let text: String

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                isHovered = hovering
                if !hovering { isShown = false }
            }
            .task(id: isHovered) {
                guard isHovered, !text.isEmpty else { return }
                try? await Task.sleep(for: .milliseconds(650))
                if !Task.isCancelled { isShown = true }
            }
            .panelOverlay(isPresented: isShown, placement: .attached(.center)) {
                TooltipBubble(text: text)
            }
    }
}

struct TooltipBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(NTheme.Fonts.caption)
            .foregroundStyle(NTheme.textPrimary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .floatingSurface(cornerRadius: NTheme.Radius.small + 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
