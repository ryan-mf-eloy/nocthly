import CoreGraphics
import NocthlyCapture
import NocthlyCore

/// The tools of the editor.
nonisolated enum EditorTool: String, CaseIterable, Hashable, Sendable {
    case select, arrow, line, rectangle, ellipse, freehand, highlighter, text, step, blur, pixelate, crop

    /// Pressed alone, without modifiers.
    var key: String {
        switch self {
        case .select: "v"
        case .arrow: "a"
        case .line: "l"
        case .rectangle: "r"
        case .ellipse: "o"
        case .freehand: "p"
        case .highlighter: "h"
        case .text: "t"
        case .step: "n"
        case .blur: "b"
        case .pixelate: "x"
        case .crop: "c"
        }
    }

    var title: String {
        switch self {
        case .select: L("Selecionar", "Select")
        case .arrow: L("Seta", "Arrow")
        case .line: L("Linha", "Line")
        case .rectangle: L("Retângulo", "Rectangle")
        case .ellipse: L("Elipse", "Ellipse")
        case .freehand: L("Lápis", "Pencil")
        case .highlighter: L("Marca-texto", "Highlighter")
        case .text: L("Texto", "Text")
        case .step: L("Numeração", "Numbered step")
        case .blur: L("Desfocar", "Blur")
        case .pixelate: L("Pixelizar", "Pixelate")
        case .crop: L("Cortar", "Crop")
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .freehand: "pencil.tip"
        case .highlighter: "highlighter"
        case .text: "textformat"
        case .step: "1.circle"
        case .blur: "drop.halffull"
        case .pixelate: "squareshape.split.3x3"
        case .crop: "crop"
        }
    }

    /// What dragging with this tool draws.
    var kind: Annotation.Kind? {
        switch self {
        case .select, .crop, .text: nil
        case .arrow: .arrow
        case .line: .line
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        case .freehand: .freehand
        case .highlighter: .highlighter
        case .step: .step
        case .blur: .blur
        case .pixelate: .pixelate
        }
    }

    /// The next stroke usually starts on top of the last one, so the last one must not catch it.
    var leavesSelected: Bool { self != .freehand && self != .highlighter }
}

/// One button of the strip: a tool, or tools that are variants of one another.
nonisolated enum EditorToolGroup: String, CaseIterable, Hashable, Sendable {
    case select, arrow, shape, text, step, blur, crop

    var tools: [EditorTool] {
        switch self {
        case .select: [.select]
        case .arrow: [.arrow, .line, .freehand, .highlighter]
        case .shape: [.rectangle, .ellipse]
        case .text: [.text]
        case .step: [.step]
        case .blur: [.blur, .pixelate]
        case .crop: [.crop]
        }
    }
}

extension EditorTool {
    nonisolated var group: EditorToolGroup { EditorToolGroup.allCases.first { $0.tools.contains(self) } ?? .select }
}

extension Annotation.Kind {
    nonisolated var title: String {
        switch self {
        case .arrow: EditorTool.arrow.title
        case .line: EditorTool.line.title
        case .rectangle: EditorTool.rectangle.title
        case .ellipse: EditorTool.ellipse.title
        case .freehand: EditorTool.freehand.title
        case .highlighter: EditorTool.highlighter.title
        case .text: EditorTool.text.title
        case .step: EditorTool.step.title
        case .blur: EditorTool.blur.title
        case .pixelate: EditorTool.pixelate.title
        }
    }

    nonisolated var hasColor: Bool { self != .blur && self != .pixelate }
    nonisolated var hasFill: Bool { self == .rectangle || self == .ellipse || self == .text }
    /// Text and steps have a size; the others a stroke.
    nonisolated var isSized: Bool { self == .text || self == .step }
}

/// Three thicknesses are enough to choose from at a glance.
nonisolated enum EditorWeight: Int, CaseIterable, Hashable, Sendable {
    case thin, medium, thick

    /// Points on the display the capture came from.
    var lineWidth: CGFloat {
        switch self {
        case .thin: 2
        case .medium: 4
        case .thick: 8
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .thin: 14
        case .medium: 20
        case .thick: 34
        }
    }

    func title(isSized: Bool) -> String {
        switch self {
        case .thin: isSized ? L("Pequeno", "Small") : L("Fino", "Thin")
        case .medium: L("Médio", "Medium")
        case .thick: isSized ? L("Grande", "Large") : L("Grosso", "Thick")
        }
    }

    /// The closest one to a style, whose sizes may have been changed by dragging.
    init(of style: AnnotationStyle, isSized: Bool, scale: CGFloat) {
        let value = (isSized ? style.fontSize : style.lineWidth) / max(scale, 0.1)
        self = Self.allCases.min {
            abs((isSized ? $0.fontSize : $0.lineWidth) - value) < abs((isSized ? $1.fontSize : $1.lineWidth) - value)
        } ?? .medium
    }

    func applied(to style: AnnotationStyle, scale: CGFloat) -> AnnotationStyle {
        var style = style
        style.lineWidth = lineWidth * scale
        style.fontSize = fontSize * scale
        return style
    }
}

/// The colours on offer: enough to tell things apart, few enough to be seen at once.
nonisolated enum EditorPalette {
    static let colors: [AnnotationColor] = [.red, .yellow, .green, .blue, .white, .black]

    static var names: [String] {
        [L("Vermelho", "Red"), L("Amarelo", "Yellow"), L("Verde", "Green"), L("Azul", "Blue"), L("Branco", "White"), L("Preto", "Black")]
    }
}
