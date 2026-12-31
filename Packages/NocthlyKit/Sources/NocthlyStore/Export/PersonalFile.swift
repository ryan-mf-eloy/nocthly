import Foundation
import NocthlyCore

/// All that makes the assistant know the person, for the export.
struct PersonalFile: Encodable {
    struct Source: Encodable {
        var title: String
        var kind: KnowledgeSource.Kind
        var path: String?
        var projectID: UUID?
    }

    var userName: String
    var userAliases: [String]
    var instructions: String
    var preferences: AppSettings.Assistant
    var terms: [GlossaryTerm]
    /// The last changed first.
    var memories: [Memory]
    var knowledge: [Source]

    var isEmpty: Bool {
        userName.isEmpty && userAliases.isEmpty && instructions.isEmpty && preferences == AppSettings.Assistant()
            && terms.isEmpty && memories.isEmpty && knowledge.isEmpty
    }

    /// - Parameter project: its name.
    func page(project: (UUID?) -> String?) -> String {
        func suffix(_ id: UUID?) -> String { project(id).map { " (\($0))" } ?? "" }
        var parts = ["# " + L("O que o assistente sabe", "What the assistant knows")]
        func add(_ title: String, _ lines: [String]) {
            if !lines.isEmpty { parts += ["## " + title, lines.joined(separator: "\n")] }
        }
        let about = [
            (L("Nome", "Name"), ([userName] + userAliases).filter { !$0.isEmpty }.joined(separator: ", ")), (L("O que faz", "What they do"), preferences.role),
        ]
        add(L("Preferências", "Preferences"), about.filter { !$0.1.isEmpty }.map { "- \($0.0): \($0.1)" })
        if !instructions.isEmpty { parts += ["### " + L("Instruções", "Instructions"), instructions] }
        add(L("Jargões", "Glossary"), terms.map { term in
            let sounds = term.sounds.isEmpty ? "" : " " + L("Soa como", "Sounds like") + ": \(term.sounds.joined(separator: ", "))."
            return "- **\(term.term)**\(suffix(term.projectID))" + (term.meaning.isEmpty ? "" : ": \(term.meaning)") + sounds
        })
        add(L("Memória", "Memory"), memories.map { "- \($0.text.split(whereSeparator: \.isNewline).joined(separator: " "))\(suffix($0.projectID))" })
        add(L("Conhecimento", "Knowledge"), knowledge.map { "- \($0.title)\(suffix($0.projectID))" + ($0.path.map { ": `\($0)`" } ?? "") })
        return parts.joined(separator: "\n\n") + "\n"
    }
}
