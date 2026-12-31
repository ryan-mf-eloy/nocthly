import Foundation
import NocthlyCore
import NocthlyDesign
import Observation
import SwiftUI

/// What a toolbar button, a shortcut or the slash menu can do to the text.
public nonisolated enum EditorCommand: Hashable, Sendable {
    /// 1 to 3; 0 turns the line back into plain text.
    case heading(Int)
    case bold, italic, strikethrough, code
    case codeBlock, quote, divider, table
    case bulletList, numberedList, taskList
    /// Turns the selection into a link and leaves the caret where the address goes.
    case link
    case indent, outdent
    case find
}

/// Formats at the caret, to light up toolbar buttons.
public nonisolated struct EditorFormats: Hashable, Sendable {
    public var heading: Int?
    public var isBold = false
    public var isItalic = false
    public var isStrikethrough = false
    public var isCode = false
    public var isCodeBlock = false
    public var isQuote = false
    public var isBulletList = false
    public var isNumberedList = false
    public var isTaskList = false
    public init() {}
}

/// Something `[[` can link to.
public nonisolated struct EditorLinkSuggestion: Hashable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var detail: String
    public init(id: UUID, title: String, detail: String = "") {
        self.id = id
        self.title = title
        self.detail = detail
    }
}

public nonisolated enum EditorLinkTarget: Hashable, Sendable {
    case web(URL)
    /// The title inside `[[…]]`.
    case note(title: String)
}

/// An extra entry of the slash menu, e.g. an AI action.
public nonisolated struct EditorSlashAction: Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var symbol: String
    public init(id: String, title: String, symbol: String) {
        self.id = id
        self.title = title
        self.symbol = symbol
    }
}

/// How text looks while something is happening to it.
public nonisolated enum EditorMark: Hashable, Sendable {
    /// What a request is about. It is remembered while the caret goes to another field.
    case chosen
    /// Something is being written for it. A light crosses the text.
    case working
    /// It was just changed, and the person has not said yet whether it stays.
    case changed
}

/// What the editor needs from the screen around it. It does not offer what is left out.
public struct EditorHooks {
    /// The file behind the path of an image in the text. `nil` shows a placeholder.
    public var imageURL: (_ path: String) -> URL? = { _ in nil }
    /// Stores a pasted or dropped image and returns the path to write in the text, or `nil` to ignore it.
    public var saveImage: ((_ data: Data) -> String?)?
    /// Asks for an image, for the slash menu, and returns its path.
    public var pickImage: (() async -> String?)?
    /// Notes for `[[`.
    public var linkSuggestions: ((_ query: String) async -> [EditorLinkSuggestion])?
    public var open: (EditorLinkTarget) -> Void = { _ in }
    /// Shown last in the slash menu.
    public var slashActions: [EditorSlashAction] = []
    public var performSlashAction: (_ id: String) -> Void = { _ in }
    /// Opens the actions for the selected text. The strip over a selection then ends with the face of Nocthly.
    public var ask: (@MainActor () -> Void)?
    /// Tab and Esc, while text is marked as changed; and Esc, while it is being worked on.
    public var answerMark: ((_ accepts: Bool) -> Void)?
    public init() {}
}

/// The screen's handle on a mounted editor. One per editor.
@Observable
public final class EditorController {
    public internal(set) var formats = EditorFormats()
    /// Selected Markdown, or empty.
    public internal(set) var selectedText = ""
    public internal(set) var canUndo = false
    public internal(set) var canRedo = false
    /// What is typed goes to the text.
    public internal(set) var isFocused = false
    /// Where the marked text is, from the top left corner of the editor. `nil` when that is all of it, or out of sight.
    public internal(set) var markFrame: CGRect?
    @ObservationIgnored weak var target: (any EditorCommandTarget)?

    public init() {}

    public func perform(_ command: EditorCommand) { target?.perform(command) }
    public func undo() { target?.undo() }
    public func redo() { target?.redo() }
    public func focus() { target?.focus() }
    /// The editor is on screen. Without it the other calls do nothing.
    public var isMounted: Bool { target != nil }
    /// Replaces the selection, or inserts at the caret. One undo step.
    public func replaceSelection(with markdown: String) { target?.replaceSelection(with: markdown) }
    /// Replaces the whole text. One undo step, unlike setting the binding.
    public func replaceAll(with markdown: String) { target?.replaceAll(with: markdown) }
    /// Marks the selection, or all the text when nothing is selected; `.changed` marks what the last edit wrote.
    /// `nil` takes the mark away.
    public func mark(_ mark: EditorMark?) { target?.mark(mark) }
}

protocol EditorCommandTarget: AnyObject {
    func perform(_ command: EditorCommand)
    func undo()
    func redo()
    func focus()
    func replaceSelection(with markdown: String)
    func replaceAll(with markdown: String)
    func mark(_ mark: EditorMark?)
}

/// A Markdown editor that styles the text as it is typed. Fills the space it is given and scrolls by itself.
///
/// Give each document its own identity with `.id(…)`, so that undo and the caret do not cross documents.
public struct MarkdownEditor: View {
    @Binding private var text: String
    private let controller: EditorController
    private let fontSize: CGFloat
    private let placeholder: String
    private let titlesFirstLine: Bool
    private let isEditable: Bool
    private let hooks: EditorHooks
    private let staging: EditorStaging?
    @State private var model = EditorModel()

    /// - Parameter titlesFirstLine: shows a short first line as the title of the text, without anything typed for it.
    public init(
        text: Binding<String>, controller: EditorController, fontSize: CGFloat = 15, placeholder: String = "",
        titlesFirstLine: Bool = false, isEditable: Bool = true, hooks: EditorHooks = EditorHooks()
    ) {
        self.init(
            text: text, controller: controller, fontSize: fontSize, placeholder: placeholder, titlesFirstLine: titlesFirstLine,
            isEditable: isEditable, hooks: hooks, staging: nil
        )
    }

    init(
        text: Binding<String>, controller: EditorController, fontSize: CGFloat = 15, placeholder: String = "",
        titlesFirstLine: Bool = false, isEditable: Bool = true, hooks: EditorHooks = EditorHooks(), staging: EditorStaging?
    ) {
        _text = text
        self.controller = controller
        self.fontSize = fontSize
        self.placeholder = placeholder
        self.titlesFirstLine = titlesFirstLine
        self.isEditable = isEditable
        self.hooks = hooks
        self.staging = staging
    }

    public var body: some View {
        VStack(spacing: 0) {
            if model.isFinding {
                EditorFindBar(model: model, isEditable: isEditable).transition(.move(edge: .top).combined(with: .opacity))
            }
            surface
                .overlay(alignment: .topLeading) { if text.isEmpty { hint } }
                .mask { EditorTextMask(model: model) }
                .overlay { EditorMarkLayer(model: model) }
                .overlay(alignment: .topLeading) { EditorTickLayer(model: model) }
                .overlay(alignment: .topTrailing) { EditorScrollThumb(model: model) }
                .overlay { EditorSelectionLayer(model: model, controller: controller, ask: hooks.ask) }
                .overlay { EditorPopupLayer(model: model) }
        }
        .nAnimation(.control, value: model.isFinding)
    }

    private var surface: some View {
        EditorSurface(
            text: $text, model: model, controller: controller, fontSize: fontSize, placeholder: placeholder,
            isEditable: isEditable, titlesFirstLine: titlesFirstLine, hooks: hooks, staging: staging
        )
    }

    private var hint: some View {
        Text(placeholder)
            .font(titlesFirstLine ? EditorTheme.titleHint(fontSize) : NTypeface.font(fontSize))
            .foregroundStyle(NTheme.textTertiary)
            // Where the first letter will be.
            .padding(.horizontal, 4)
            .padding(.vertical, 8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
