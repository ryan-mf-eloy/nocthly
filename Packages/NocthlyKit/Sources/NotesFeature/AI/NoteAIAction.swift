import Foundation
import NocthlyCore
import NocthlyEditor

/// What the AI can do to a note.
nonisolated enum NoteAIAction: Hashable, Sendable {
    case improve, shorten, fix, proceed, summarize, extractTasks
    case translate(AppLanguage)
    /// Something the person asked for in their own words.
    case custom(String)

    /// The ones with a button.
    static let all: [NoteAIAction] = [
        .improve, .shorten, .fix, .proceed, .summarize, .extractTasks, .translate(.english), .translate(.portuguese),
    ]

    var title: String {
        switch self {
        case .proceed: L("Continuar", "Continue")
        case .improve: L("Melhorar", "Improve")
        case .shorten: L("Encurtar", "Shorten")
        case .fix: L("Corrigir", "Fix")
        case .summarize: L("Resumir", "Summarize")
        case .extractTasks: L("Extrair tarefas", "Extract tasks")
        case .translate(.english): L("Em inglês", "In English")
        case .translate(.portuguese): L("Em português", "In Portuguese")
        case .custom(let request): request
        }
    }

    /// Longer, for the slash menu, where nothing around it says that this is AI.
    var menuTitle: String {
        switch self {
        case .proceed: L("Continuar escrevendo com IA", "Continue writing with AI")
        case .improve: L("Melhorar a nota com IA", "Improve the note with AI")
        case .shorten: L("Encurtar a nota com IA", "Shorten the note with AI")
        case .fix: L("Corrigir a nota com IA", "Fix the note with AI")
        case .summarize: L("Resumir com IA", "Summarize with AI")
        case .extractTasks: L("Extrair tarefas com IA", "Extract tasks with AI")
        case .translate(.english): L("Traduzir para o inglês", "Translate to English")
        case .translate(.portuguese): L("Traduzir para o português", "Translate to Portuguese")
        case .custom: L("Pedir à IA", "Ask AI")
        }
    }

    var symbol: String {
        switch self {
        case .proceed: "text.append"
        case .improve: "wand.and.stars"
        case .shorten: "arrow.down.right.and.arrow.up.left"
        case .fix: "textformat.abc.dottedunderline"
        case .summarize: "text.alignleft"
        case .extractTasks: "checklist"
        case .translate: "globe"
        case .custom: "face.smiling"
        }
    }

    /// The result stands for the original text, so it takes its place.
    var rewrites: Bool {
        switch self {
        case .improve, .shorten, .fix, .translate: true
        case .proceed, .summarize, .extractTasks, .custom: false
        }
    }

    var purpose: ModelPurpose {
        switch self {
        case .summarize, .extractTasks: .summary
        case .proceed, .improve, .shorten, .fix, .translate, .custom: .assistant
        }
    }
}

/// The AI entries of the editor's slash menu.
enum NoteSlashMenu {
    private static let askID = "ai.ask"

    static var actions: [EditorSlashAction] {
        let ask = NoteAIAction.custom("")
        return [EditorSlashAction(id: askID, title: ask.menuTitle, symbol: ask.symbol)]
            + NoteAIAction.all.enumerated().map { index, action in
                EditorSlashAction(id: "ai.\(index)", title: action.menuTitle, symbol: action.symbol)
            }
    }

    /// `nil` asks what to do.
    static func action(for id: String) -> NoteAIAction? {
        NoteAIAction.all.enumerated().first { "ai.\($0.offset)" == id }?.element
    }
}
