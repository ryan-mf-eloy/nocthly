import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The sign of the project, which opens the colours and the symbols it can have.
struct PaletteButton: View {
    enum Choice { case color(String), symbol(String) }

    let project: Project
    @Binding var isOpen: Bool
    let onChoose: @MainActor (Choice) -> Void

    var body: some View {
        PlainButton(cornerRadius: 17) { isOpen.toggle() } label: { isHovered in
            ProjectSign(project: project, side: 34)
                .overlay { Circle().strokeBorder(NProject.color(project).opacity(isHovered || isOpen ? 0.6 : 0), lineWidth: 1) }
        }
        .nAnimation(.control, value: project.symbol)
        .nAnimation(.control, value: project.colorHex)
        .nTooltip(L("Mudar cor e símbolo", "Change colour and symbol"))
        .accessibilityLabel(L("Cor e símbolo", "Colour and symbol"))
        .nPopover(isPresented: $isOpen) { ProjectPalette(project: project, onChoose: onChoose) }
    }
}

/// Colours, symbols and emoji. It stays open while the person tries them, and the page behind shows each one at once.
private struct ProjectPalette: View {
    /// The list of the system opens in a window of its own, which screen sharing would show.
    private static let emoji = ["🚀", "💡", "🎯", "📚", "🧪", "🎨", "🎬", "🎧", "💻", "📈", "💰", "🧾", "🤝", "🌎", "🏡", "🌱", "⚽️", "🍳", "🐶", "❤️", "⭐️", "🔥", "🎓", "✈️"]
    private static let side: CGFloat = 32

    let project: Project
    let onChoose: @MainActor (PaletteButton.Choice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            grid(Project.colors) { hex in
                cell(isSelected: project.colorHex == hex, name: Self.name(of: hex), choice: .color(hex)) {
                    Circle().fill(Color.readable(hex: hex)).frame(width: 18, height: 18)
                }
            }
            NDivider()
            grid(Project.symbols) { symbol in
                cell(isSelected: project.symbol == symbol, name: symbol.replacingOccurrences(of: ".", with: " "), choice: .symbol(symbol)) {
                    Image(systemName: symbol).font(NTheme.Fonts.symbol(14)).foregroundStyle(NProject.color(project))
                }
            }
            NDivider()
            grid(Self.emoji) { emoji in
                cell(isSelected: project.symbol == emoji, name: emoji, choice: .symbol(emoji)) { Text(emoji).font(.system(size: 16)) }
            }
        }
        .padding(NTheme.Space.m)
        .fixedSize()
        .nAnimation(.control, value: project.colorHex)
        .nAnimation(.control, value: project.symbol)
    }

    private func grid(_ values: [String], @ViewBuilder cell: @escaping (String) -> some View) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.side), spacing: 2), count: 8), alignment: .leading, spacing: 2) {
            ForEach(values, id: \.self) { cell($0) }
        }
    }

    private func cell(isSelected: Bool, name: String, choice: PaletteButton.Choice, @ViewBuilder picture: @escaping () -> some View) -> some View {
        PlainButton(cornerRadius: Self.side / 2) { onChoose(choice) } label: { isHovered in
            picture()
                .frame(width: Self.side, height: Self.side)
                .background(NTheme.textPrimary.opacity(isSelected ? 0.16 : isHovered ? 0.08 : 0), in: Circle())
        }
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private static func name(of hex: String) -> String {
        let names = [
            L("Lilás", "Lilac"), L("Azul", "Blue"), L("Menta", "Mint"), L("Verde", "Green"), L("Amarelo", "Yellow"), L("Pêssego", "Peach"),
            L("Rosa", "Pink"), L("Violeta", "Violet"),
        ]
        return Project.colors.firstIndex(of: hex).flatMap { names.indices.contains($0) ? names[$0] : nil } ?? hex
    }
}
