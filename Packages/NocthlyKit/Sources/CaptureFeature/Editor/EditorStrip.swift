import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The tools, in one strip that floats below the picture. The tools never move; what the one in hand can change comes
/// in beside them and leaves with it.
struct EditorStrip: View {
    let model: AnnotationEditorModel
    @Environment(\.nHasKeyboard) private var hasKeyboard

    var body: some View {
        HStack(spacing: 0) {
            tools
            if model.cropDraft != nil {
                StripDivider()
                CropControls(model: model).transition(.stripOptions)
            } else {
                if showsVariants {
                    StripDivider()
                    variants.transition(.stripOptions)
                }
                if let kind = model.styledKind, kind.hasColor {
                    StripDivider()
                    look(of: kind).transition(.stripOptions)
                }
                if model.tool == .select, model.document.selectedID != nil {
                    StripDivider()
                    SelectionMenu(model: model).transition(.stripOptions)
                }
            }
        }
        .padding(6)
        .frame(height: EditorMetrics.strip)
        .floatingSurface(cornerRadius: EditorMetrics.strip / 2)
        .shadow(color: .black.opacity(0.45), radius: 18, y: 6)
        // The canvas below would take clicks between the buttons.
        .contentShape(Capsule())
        .onTapGesture {}
        .fixedSize()
        .nAnimation(.control, value: model.styledKind)
        .nAnimation(.control, value: model.tool)
        .nAnimation(.control, value: model.document.selectedID != nil)
        .keyboardZone(false)
    }

    private func named(_ title: String, _ key: String) -> String { hasKeyboard ? "\(title)  \(key.uppercased())" : title }

    private var tools: some View {
        HStack(spacing: 0) {
            ForEach(EditorToolGroup.allCases, id: \.self) { group in
                let tool = model.shown(group)
                NIconButton(tool.symbol, label: named(tool.title, tool.key), isSelected: model.tool == tool) { model.choose(group: group) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Ferramentas", "Tools"))
    }

    /// With a mark of another kind selected, the variants of the tool would seem to change it.
    private var showsVariants: Bool {
        model.tool.group.tools.count > 1 && (model.document.selected.map { $0.kind == model.tool.kind } ?? true)
    }

    /// The others of its kind. Choosing one trades places with the one in hand.
    private var variants: some View {
        HStack(spacing: 0) {
            ForEach(model.tool.group.tools.filter { $0 != model.tool }, id: \.self) { tool in
                StripButton(label: named(tool.title, tool.key), isSelected: false) { model.choose(tool) } content: {
                    Image(systemName: tool.symbol).font(NTheme.Fonts.symbol(12.5))
                }
                .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Variantes", "Variants"))
    }

    private func look(of kind: Annotation.Kind) -> some View {
        HStack(spacing: 0) {
            colors
            Color.clear.frame(width: 6, height: 1)
            ForEach(EditorWeight.allCases, id: \.self) { weight in
                StripButton(label: weight.title(isSized: kind.isSized), isSelected: model.weight == weight) { model.setWeight(weight) } content: {
                    if kind.isSized {
                        Text(verbatim: "A").font(NTheme.Fonts.number([10, 13, 17][weight.rawValue]))
                    } else {
                        Capsule().frame(width: 14, height: [1.5, 3, 5.5][weight.rawValue])
                    }
                }
            }
            if kind.hasFill {
                StripButton(
                    label: named(kind == .text ? L("Fundo colorido", "Color label") : L("Preencher", "Fill"), "F"),
                    isSelected: model.currentStyle.isFilled
                ) { model.toggleFill() } content: {
                    Image(systemName: kind == .text ? "a.square.fill" : kind == .ellipse ? "circle.fill" : "rectangle.fill")
                        .font(NTheme.Fonts.symbol(12))
                }
            }
        }
    }

    private var colors: some View {
        HStack(spacing: 0) {
            ForEach(Array(zip(EditorPalette.colors, EditorPalette.names).enumerated()), id: \.offset) { index, entry in
                Swatch(color: entry.0, name: named(entry.1, "\(index + 1)"), isSelected: entry.0 == model.currentStyle.color) {
                    model.setColor(entry.0)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Cor", "Color"))
    }
}

extension AnyTransition {
    /// Out of the tools, to the right.
    fileprivate static var stripOptions: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(x: -14)), removal: .opacity)
    }
}

private struct StripDivider: View {
    var body: some View { NDivider(isVertical: true).frame(height: 16).padding(.horizontal, 6).transition(.opacity) }
}

/// A choice of the strip: quiet until it is the one in use.
private struct StripButton<Content: View>: View {
    let label: String
    let isSelected: Bool
    let action: @MainActor () -> Void
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            content
                .foregroundStyle(isSelected || isHovered ? NTheme.textPrimary : NTheme.textTertiary)
                .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(FadingPress())
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isHovered)
        .nTooltip(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
                // Black needs an edge to be seen on the strip.
                .overlay { Circle().strokeBorder(NTheme.textPrimary.opacity(color == .black ? 0.5 : 0.28), lineWidth: color == .black ? 1 : NTheme.hairline) }
                .frame(width: 13, height: 13)
                .scaleEffect(isHovered && !isSelected ? 1.18 : 1)
                .overlay {
                    Circle().strokeBorder(NTheme.textPrimary, lineWidth: 1.5).frame(width: 20, height: 20)
                        .scaleEffect(isSelected ? 1 : 0.6).opacity(isSelected ? 1 : 0)
                }
                .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(FadingPress())
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isHovered)
        .nAnimation(.control, value: isSelected)
        .nTooltip(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// What can be done to the selected mark besides changing its looks.
private struct SelectionMenu: View {
    let model: AnnotationEditorModel
    @Environment(\.nHasKeyboard) private var hasKeyboard

    var body: some View {
        NMenu(items, label: L("Marca selecionada", "Selected mark"), width: 220, alignment: .trailing) { isOpen in
            MenuTriggerDots(isOpen: isOpen).onChange(of: isOpen) { _, isOpen in if !isOpen { model.onFocus() } }
        }
    }

    private func keys(_ keys: String) -> String? { hasKeyboard ? keys : nil }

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
            NMenuItem(L("Duplicar", "Duplicate"), symbol: "plus.square.on.square", shortcut: keys("⌘D")) { model.duplicateSelection() },
            NMenuItem(L("Para a frente", "To the front"), symbol: "square.3.layers.3d.top.filled", shortcut: keys("⇧⌘]")) { model.arrange(.front) },
            NMenuItem(L("Para trás", "To the back"), symbol: "square.3.layers.3d.bottom.filled", shortcut: keys("⇧⌘[")) { model.arrange(.back) },
            .separator,
            NMenuItem(L("Apagar", "Delete"), symbol: "trash", shortcut: keys("⌫"), isDestructive: true) { model.deleteSelection() },
        ]
    }
}

private struct CropControls: View {
    let model: AnnotationEditorModel

    var body: some View {
        HStack(spacing: 2) {
            if let crop = model.cropDraft {
                Text(CaptureText.size(width: Int(crop.width), height: Int(crop.height)))
                    .font(NTheme.Fonts.number(12)).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                    .contentTransition(.numericText())
                    .padding(.horizontal, NTheme.Space.s)
                if crop != model.document.baseRect {
                    NIconButton("arrow.up.left.and.arrow.down.right", label: L("Imagem inteira", "Whole image")) { model.resetCrop() }
                        .transition(.opacity)
                }
            }
            NIconButton("xmark", label: L("Cancelar o corte", "Cancel the crop")) { model.cancelCrop() }
            NIconButton("checkmark", label: L("Cortar", "Crop"), kind: .surface) { model.applyCrop() }
        }
    }
}
