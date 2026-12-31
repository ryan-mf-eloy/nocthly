import NocthlyCore
import SwiftUI

extension View {
    /// Takes the files dropped anywhere on it. While they are over it, it says so and what is behind steps back.
    /// - Parameter showsTarget: as if files were over it, for a picture of it.
    public func nFileDrop(showsTarget: Bool = false, onDrop: @escaping @MainActor ([URL]) -> Void) -> some View {
        modifier(FileDrop(showsTarget: showsTarget, onDrop: onDrop))
    }
}

private struct FileDrop: ViewModifier {
    let showsTarget: Bool
    let onDrop: @MainActor ([URL]) -> Void
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        let isOver = isTargeted || showsTarget
        content
            .opacity(isOver ? 0.16 : 1)
            .overlay {
                if isOver {
                    VStack(spacing: NTheme.Space.m) {
                        Image(systemName: "arrow.down.doc").font(NTheme.Fonts.symbol(26, weight: .light))
                        Text(L("Solte para anexar", "Drop to attach")).nText(.heading, NTheme.textPrimary)
                    }
                    .foregroundStyle(NTheme.textPrimary)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .offset(y: -8)))
                }
            }
            .contentShape(Rectangle())
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                if !files.isEmpty { onDrop(files) }
                return !files.isEmpty
            } isTargeted: { isTargeted = $0 }
            .nAnimation(.control, value: isOver)
    }
}
