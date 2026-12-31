import Foundation
import NocthlyCore

/// The entries of the slash menu.
nonisolated enum SlashEntry: Hashable, Identifiable, Sendable {
    case command(EditorCommand)
    case image, date, noteLink
    case action(EditorSlashAction)

    var id: String {
        switch self {
        case .command(let command): "command-\(command)"
        case .image: "image"
        case .date: "date"
        case .noteLink: "note"
        case .action(let action): "action-\(action.id)"
        }
    }

    static let builtIn: [SlashEntry] = [
        .command(.heading(1)), .command(.heading(2)), .command(.heading(3)),
        .command(.bulletList), .command(.numberedList), .command(.taskList), .command(.quote), .command(.codeBlock),
        .command(.divider), .image, .command(.table), .date, .noteLink,
    ]

    var title: String {
        switch self {
        case .command(.heading(let level)): L("Título \(level)", "Heading \(level)")
        case .command(.bulletList): L("Lista", "Bulleted list")
        case .command(.numberedList): L("Lista numerada", "Numbered list")
        case .command(.taskList): L("Lista de tarefas", "Checklist")
        case .command(.quote): L("Citação", "Quote")
        case .command(.codeBlock): L("Bloco de código", "Code block")
        case .command(.divider): L("Divisória", "Divider")
        case .command(.table): L("Tabela", "Table")
        case .command: ""
        case .image: L("Imagem", "Image")
        case .date: L("Data de hoje", "Today’s date")
        case .noteLink: L("Link para nota", "Link to note")
        case .action(let action): action.title
        }
    }

    var symbol: String {
        switch self {
        case .command(.heading(1)): "textformat.size.larger"
        case .command(.heading(2)): "textformat.size"
        case .command(.heading): "textformat.size.smaller"
        case .command(.bulletList): "list.bullet"
        case .command(.numberedList): "list.number"
        case .command(.taskList): "checklist"
        case .command(.quote): "text.quote"
        case .command(.codeBlock): "chevron.left.forwardslash.chevron.right"
        case .command(.divider): "minus"
        case .command(.table): "tablecells"
        case .command: "textformat"
        case .image: "photo"
        case .date: "calendar"
        case .noteLink: "link"
        case .action(let action): action.symbol
        }
    }

    /// What it types, shown on the right.
    var hint: String? {
        switch self {
        case .command(.heading(let level)): String(repeating: "#", count: level)
        case .command(.bulletList): "-"
        case .command(.numberedList): "1."
        case .command(.taskList): "[]"
        case .command(.quote): ">"
        case .command(.codeBlock): "```"
        case .command(.divider): "---"
        case .noteLink: "[["
        default: nil
        }
    }

    /// Other words people type for the same thing, in both languages.
    private var keywords: [String] {
        switch self {
        case .command(.heading(let level)): ["titulo \(level)", "titulo\(level)", "heading \(level)", "heading\(level)", "h\(level)", "cabecalho \(level)"]
        case .command(.bulletList): ["lista", "marcadores", "topicos", "list", "bulleted list", "ul"]
        case .command(.numberedList): ["lista numerada", "numeros", "numbered list", "ordered list", "ol"]
        case .command(.taskList): ["lista de tarefas", "checklist", "tarefa", "afazeres", "todo", "to-do", "task list"]
        case .command(.quote): ["citacao", "quote", "blockquote"]
        case .command(.codeBlock): ["codigo", "bloco de codigo", "code block"]
        case .command(.divider): ["divisoria", "linha", "separador", "divider", "line", "hr"]
        case .command(.table): ["tabela", "table", "grid"]
        case .command: []
        case .image: ["imagem", "foto", "image", "picture", "photo"]
        case .date: ["data", "hoje", "date", "today"]
        case .noteLink: ["link para nota", "nota", "note link", "link to note"]
        case .action: []
        }
    }

    /// The entries that match, best first. With nothing typed, all of them in order.
    /// - Parameter hidden: what the screen around the editor cannot do.
    static func filter(_ query: String, actions: [EditorSlashAction], without hidden: Set<SlashEntry> = []) -> [SlashEntry] {
        let all = builtIn.filter { !hidden.contains($0) } + actions.map(SlashEntry.action)
        let query = fold(query.trimmingCharacters(in: .whitespaces))
        guard !query.isEmpty else { return all }
        return all.enumerated()
            .compactMap { index, entry in entry.rank(of: query).map { (rank: $0, index: index, entry: entry) } }
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
            .map(\.entry)
    }

    /// 0 for the start of the title, 1 for the start of another name, 2 for the start of a word inside either.
    private func rank(of query: String) -> Int? {
        let title = Self.fold(title)
        if title.hasPrefix(query) { return 0 }
        if keywords.contains(where: { $0.hasPrefix(query) }) { return 1 }
        return ([title] + keywords).contains { $0.contains(" " + query) } ? 2 : nil
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    static func dateText(_ date: Date, in language: AppLanguage = .current, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .long, time: .omitted, locale: language.locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }
}
