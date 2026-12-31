import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A field that adds aliases and, below it, the ones already there. Return or a comma adds one; Delete in the empty
/// field removes the last.
struct AliasEditor: View {
    @Binding var aliases: [String]
    /// The main name, which does not need to be repeated.
    let name: String
    /// Told while the field has the keyboard.
    var isTyping: Binding<Bool>?
    @State private var draft = ""
    @State private var isFocused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NTextField(
                AliasList(aliases).isFull ? L("Limite de \(AliasList.limit) apelidos", "Limit of \(AliasList.limit) nicknames") : L("Adicionar apelido", "Add nickname"),
                text: $draft, label: L("Apelidos e outras formas de chamar", "Nicknames and other ways to call you"), isFocused: $isFocused,
                onSubmit: commit
            )
            .disabled(AliasList(aliases).isFull)
            .onKeyPress(keys: [.delete, KeyEquivalent("\u{7F}")]) { _ in
                guard draft.isEmpty, !aliases.isEmpty else { return .ignored }
                change { $0.removeLast() }
                return .handled
            }
            if !aliases.isEmpty {
                WrapLayout(spacing: 6) {
                    ForEach(aliases, id: \.self) { alias in
                        AliasChip(alias: alias) { change { $0.remove(alias) } }
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L("Apelidos", "Nicknames"))
            }
        }
        .nAnimation(.control, value: aliases)
        .onChange(of: draft) { _, text in
            if text.contains(where: { ",;".contains($0) }) { commit() }
        }
        .onChange(of: isFocused) { _, isFocused in
            isTyping?.wrappedValue = isFocused
            if !isFocused { commit() }
        }
        .onDisappear(perform: commit)
    }

    private func commit() {
        guard !draft.isEmpty else { return }
        let text = draft
        draft = ""
        change { $0.add(text, besides: name) }
    }

    private func change(_ body: (inout AliasList) -> Void) {
        var list = AliasList(aliases)
        body(&list)
        if list.names != aliases { aliases = list.names }
    }
}

private struct AliasChip: View {
    let alias: String
    let onRemove: @MainActor () -> Void

    var body: some View {
        SurfaceButton(radius: 13, action: onRemove) { isHovered in
            HStack(spacing: 5) {
                Text(alias).font(NTheme.Fonts.label).lineLimit(1).truncationMode(.tail)
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textSecondary)
            }
            .padding(.leading, 11)
            .padding(.trailing, 9)
            .frame(minHeight: 26)
            .frame(maxWidth: 220)
            .fixedSize(horizontal: true, vertical: false)
            .background(isHovered ? NTheme.surfacePressed : NTheme.surfaceActive, in: Capsule())
        }
        .accessibilityLabel(L("Remover \(alias)", "Remove \(alias)"))
    }
}

/// Places its views side by side and goes to the next line when they no longer fit.
nonisolated struct WrapLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let lines = lines(for: subviews, width: proposal.width ?? .infinity)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        var y = bounds.minY
        for line in lines(for: subviews, width: bounds.width) {
            var x = bounds.minX
            for (index, size) in line.items {
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (line.height - size.height) / 2), anchor: .topLeading, proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += line.height + spacing
        }
    }

    private struct Line {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(for subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            let fits = lines.last.map { $0.width + spacing + size.width <= width } ?? false
            if !fits { lines.append(Line()) }
            let last = lines.count - 1
            lines[last].width += (lines[last].items.isEmpty ? 0 : spacing) + size.width
            lines[last].height = max(lines[last].height, size.height)
            lines[last].items.append((index, size))
        }
        return lines
    }
}
