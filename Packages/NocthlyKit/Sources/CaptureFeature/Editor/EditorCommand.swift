import CoreGraphics

/// What a key does in the editor while no text is being typed.
nonisolated enum EditorCommand: Hashable, Sendable {
    case tool(EditorTool)
    /// Position in the palette.
    case color(Int)
    case thinner, thicker, toggleFill
    case delete, duplicate
    case bringForward, sendBackward, bringToFront, sendToBack
    case nudge(dx: CGFloat, dy: CGFloat)
    case undo, redo
    case copy, save, saveCopy
    case zoomIn, zoomOut, zoomToFit
    case confirm, escape, close

    init?(_ key: KeyInput) {
        let modifiers = key.modifiers
        if modifiers.contains(.command) {
            guard let command = Self.withCommand(key.characters, modifiers.subtracting(.command)) else { return nil }
            self = command
            return
        }
        guard modifiers.isDisjoint(with: [.control, .option]) else { return nil }
        if let direction = key.direction {
            let step: CGFloat = modifiers.contains(.shift) ? 10 : 1
            self = .nudge(dx: direction.dx * step, dy: direction.dy * step)
            return
        }
        switch key.code {
        case KeyInput.Code.escape: self = .escape
        case KeyInput.Code.return, KeyInput.Code.enter: self = .confirm
        case KeyInput.Code.delete, KeyInput.Code.forwardDelete: self = .delete
        default:
            if let tool = EditorTool.allCases.first(where: { $0.key == key.characters }) {
                self = .tool(tool)
            } else if key.characters == "f" {
                self = .toggleFill
            } else if key.characters == "[" {
                self = .thinner
            } else if key.characters == "]" {
                self = .thicker
            } else if let digit = Int(key.characters), 1...8 ~= digit {
                self = .color(digit - 1)
            } else {
                return nil
            }
        }
    }

    /// ⌘1 to ⌘7 and ⌘, belong to the panel.
    private static func withCommand(_ characters: String, _ others: KeyInput.Modifiers) -> EditorCommand? {
        switch (characters, others) {
        case ("z", []): .undo
        case ("z", .shift): .redo
        case ("c", []): .copy
        case ("s", []): .save
        case ("s", .shift): .saveCopy
        case ("d", []): .duplicate
        case ("w", []): .close
        case ("]", []): .bringForward
        case ("[", []): .sendBackward
        case ("]", .shift), ("}", .shift): .bringToFront
        case ("[", .shift), ("{", .shift): .sendToBack
        case ("=", _), ("+", _): .zoomIn
        case ("-", []): .zoomOut
        case ("0", []): .zoomToFit
        default: nil
        }
    }
}
