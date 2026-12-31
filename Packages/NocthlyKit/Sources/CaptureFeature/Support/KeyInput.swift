import AppKit
import CoreGraphics

/// A key press without AppKit, so that shortcuts can be tested.
nonisolated struct KeyInput: Hashable, Sendable {
    struct Modifiers: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let shift = Modifiers(rawValue: 1)
        static let option = Modifiers(rawValue: 2)
        static let command = Modifiers(rawValue: 4)
        static let control = Modifiers(rawValue: 8)
    }

    /// Virtual key code.
    var code: UInt16
    /// What the key types without modifiers, in lower case.
    var characters: String
    var modifiers: Modifiers

    init(code: UInt16 = .max, characters: String = "", modifiers: Modifiers = []) {
        self.code = code
        self.characters = characters.lowercased()
        self.modifiers = modifiers
    }

    enum Code {
        static let `return`: UInt16 = 36
        static let enter: UInt16 = 76
        static let space: UInt16 = 49
        static let delete: UInt16 = 51
        static let forwardDelete: UInt16 = 117
        static let escape: UInt16 = 53
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    /// The direction of an arrow key, y down.
    var direction: CGVector? {
        switch code {
        case Code.left: CGVector(dx: -1, dy: 0)
        case Code.right: CGVector(dx: 1, dy: 0)
        case Code.down: CGVector(dx: 0, dy: 1)
        case Code.up: CGVector(dx: 0, dy: -1)
        default: nil
        }
    }
}

extension KeyInput.Modifiers {
    nonisolated init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.control) { insert(.control) }
    }
}

extension KeyInput {
    init(_ event: NSEvent) {
        let modifiers = Modifiers(event.modifierFlags)
        // With Command held, `characters` is Latin even on a Cyrillic or Greek layout.
        let typed = modifiers.contains(.command) ? event.characters : event.charactersIgnoringModifiers
        self.init(code: event.keyCode, characters: typed ?? "", modifiers: modifiers)
    }
}
