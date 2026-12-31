import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Says quietly that something about the person was kept or forgotten, and takes it back.
struct MemoryLine: View {
    let change: MemoryChange
    let memories: any MemoryRepository
    @State private var state: MemoryChange.State?
    @State private var problem: String?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: state == .undone ? "bookmark.slash" : "bookmark")
                .font(NTheme.Fonts.symbol(11)).foregroundStyle(NTheme.textSecondary).frame(width: 14)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            Text(MemoryText.done(change, state ?? .stands)).nText(.caption, NTheme.textSecondary).fixedSize()
            Text(problem ?? (change.after ?? change.before)?.text ?? "")
                .nText(.caption, problem == nil ? NTheme.textPrimary : NTheme.warning)
                .strikethrough(state == .undone, color: NTheme.textTertiary)
                .lineLimit(2)
            if state == .stands {
                NButton(L("Desfazer", "Undo"), kind: .ghost, size: .small, action: undo).transition(.opacity)
            }
        }
        .frame(minHeight: NTheme.minimumTarget)
        .nAnimation(.control, value: state)
        .accessibilityElement(children: .contain)
        .task { await follow() }
    }

    /// The person may change it in the settings, or take back another line about the same.
    private func follow() async {
        let changes = memories.changes()
        await read()
        for await _ in changes { await read() }
    }

    private func read() async {
        guard let all = try? await memories.memories(in: nil) else { return }
        state = change.state(among: all)
    }

    private func undo() {
        Task {
            do {
                try await change.undo(in: memories)
                problem = nil
            } catch {
                problem = L("Não consegui desfazer. Veja em Ajustes, Assistente.", "Could not undo it. See Settings, Assistant.")
            }
            await read()
        }
    }
}
