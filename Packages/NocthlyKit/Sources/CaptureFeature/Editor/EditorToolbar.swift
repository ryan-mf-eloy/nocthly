import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Tools on the left; on the right, only what applies to the tool or the selection.
struct EditorToolbar: View {
    let model: AnnotationEditorModel
    /// A window shows every colour. The panel opens them in place.
    let isRoomy: Bool
    @State private var showsPalette = false

    var body: some View {
        HStack(spacing: 0) {
            tools
            Rectangle().fill(NTheme.line).frame(width: 1, height: 18).padding(.horizontal, NTheme.Space.s)
            ZStack(alignment: .leading) {
                if model.cropDraft != nil {
                    CropControls(model: model).transition(.opacity)
                } else if let kind = model.styledKind {
                    style(kind).transition(.opacity)
                } else {
                    Text(L("Clique em uma marca para mudá-la", "Click a mark to change it"))
                        .font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                        .padding(.leading, NTheme.Space.s)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: isRoomy ? 330 : .infinity, alignment: .leading)
        }
        .padding(.horizontal, NTheme.Space.l)
        .frame(maxWidth: .infinity)
        .disabled(model.phase != .ready)
        .opacity(model.phase == .ready ? 1 : 0.4)
        .nAnimation(.control, value: model.styledKind)
        .nAnimation(.control, value: model.tool)
        .nAnimation(.control, value: showsPalette)
        .onChange(of: model.styledKind) { showsPalette = false }
    }

    private var tools: some View {
        HStack(spacing: 0) {
            ForEach(EditorTool.allCases, id: \.self) { tool in
                NIconButton(
                    tool.symbol, label: "\(tool.title) (\(tool.key.uppercased()))", isSelected: model.tool == tool
                ) { model.choose(tool) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Ferramentas", "Tools"))
    }

    @ViewBuilder private func style(_ kind: Annotation.Kind) -> some View {
        HStack(spacing: 0) {
            if kind.hasColor {
                if isRoomy || showsPalette {
                    palette
                } else {
                    Swatch(color: model.currentStyle.color, name: L("Cor", "Color"), isSelected: false) { showsPalette = true }
                }
            }
            if isRoomy || !showsPalette {
                if kind.hasColor { weights(kind).padding(.leading, NTheme.Space.xs) }
                if kind.hasFill {
                    NIconButton(
                        kind == .text ? "a.square.fill" : "square.fill",
                        label: kind == .text ? L("Fundo colorido (F)", "Color label (F)") : L("Preencher (F)", "Fill (F)"),
                        isSelected: model.currentStyle.isFilled
                    ) { model.toggleFill() }
                }
                if model.document.selectedID != nil { SelectionMenu(model: model) }
            }
        }
    }

    private var palette: some View {
        HStack(spacing: 0) {
            ForEach(Array(zip(AnnotationColor.palette, AnnotationColor.names).enumerated()), id: \.offset) { index, entry in
                Swatch(color: entry.0, name: "\(entry.1) (\(index + 1))", isSelected: entry.0 == model.currentStyle.color) {
                    model.setColor(entry.0)
                    showsPalette = false
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Cor", "Color"))
    }

    private func weights(_ kind: Annotation.Kind) -> some View {
        HStack(spacing: 0) {
            ForEach(EditorWeight.allCases, id: \.self) { weight in
                WeightButton(weight: weight, isSized: kind.isSized, isSelected: model.weight == weight) { model.setWeight(weight) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(kind.isSized ? L("Tamanho", "Size") : L("Espessura", "Thickness"))
    }
}

private struct Swatch: View {
    let color: AnnotationColor
    let name: String
    let isSelected: Bool
    let action: @MainActor () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(cgColor: color.cgColor))
                .overlay { Circle().strokeBorder(.white.opacity(0.28)) }
                .frame(width: 14, height: 14)
                .scaleEffect(isHovered ? 1.15 : 1)
                .overlay { Circle().strokeBorder(.white, lineWidth: 1.5).frame(width: 21, height: 21).opacity(isSelected ? 1 : 0) }
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(FadingPress())
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isHovered)
        .nTooltip(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct WeightButton: View {
    let weight: EditorWeight
    let isSized: Bool
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isSized {
                    Text(verbatim: "A").font(.system(size: [10, 13, 17][weight.rawValue], weight: .semibold))
                } else {
                    Capsule().frame(width: 14, height: [1.5, 3, 5.5][weight.rawValue])
                }
            }
            .foregroundStyle(NTheme.textPrimary.opacity(isSelected ? 1 : 0.6))
            .frame(width: 28, height: 28)
            .background(isSelected ? NTheme.surfaceActive : .clear, in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(FadingPress())
        .nTooltip(weight.title(isSized: isSized))
        .accessibilityLabel(weight.title(isSized: isSized))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// What can be done to the selected mark besides changing its looks.
private struct SelectionMenu: View {
    let model: AnnotationEditorModel

    var body: some View {
        NMenu(items, label: L("Marca selecionada", "Selected mark"), width: 240, alignment: .trailing) { isOpen in
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(NTheme.textPrimary.opacity(isOpen ? 1 : 0.78))
                .frame(width: 28, height: 28)
                .background(isOpen ? NTheme.surfaceActive : .clear, in: Circle())
                .onChange(of: isOpen) { _, isOpen in if !isOpen { model.onFocus() } }
        }
    }

    private var items: [NMenuItem] {
        var items: [NMenuItem] = []
        if let number = model.stepNumber {
            items += [
                NMenuItem(L("Número maior", "Higher number"), symbol: "plus", isEnabled: number < model.stepCount) { model.setStepNumber(number + 1) },
                NMenuItem(L("Número menor", "Lower number"), symbol: "minus", isEnabled: number > 1) { model.setStepNumber(number - 1) },
                .separator,
            ]
        }
        return items + [
            NMenuItem(L("Duplicar", "Duplicate"), symbol: "plus.square.on.square", shortcut: "⌘D") { model.duplicateSelection() },
            .separator,
            NMenuItem(L("Trazer para a frente", "Bring to front"), symbol: "square.3.layers.3d.top.filled", shortcut: "⇧⌘]") { model.arrange(.front) },
            NMenuItem(L("Avançar", "Bring forward"), symbol: "chevron.up", shortcut: "⌘]") { model.arrange(.forward) },
            NMenuItem(L("Recuar", "Send backward"), symbol: "chevron.down", shortcut: "⌘[") { model.arrange(.backward) },
            NMenuItem(L("Enviar para trás", "Send to back"), symbol: "square.3.layers.3d.bottom.filled", shortcut: "⇧⌘[") { model.arrange(.back) },
            .separator,
            NMenuItem(L("Apagar", "Delete"), symbol: "trash", shortcut: "⌫", isDestructive: true) { model.deleteSelection() },
        ]
    }
}

private struct CropControls: View {
    let model: AnnotationEditorModel

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            if let crop = model.cropDraft {
                Text(CaptureText.size(width: Int(crop.width), height: Int(crop.height)))
                    .font(NTheme.Fonts.number(12))
                    .foregroundStyle(NTheme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.leading, NTheme.Space.xs)
            }
            Spacer(minLength: 0)
            NButton(L("Cancelar", "Cancel"), kind: .ghost, size: .small) { model.cancelCrop() }
            NButton(L("Cortar", "Crop"), kind: .primary, size: .small) { model.applyCrop() }
        }
    }
}
