import Foundation

/// The fixed shape of a meeting summary: four sections, always in this order and in the meeting's language.
struct SummaryDocument: Hashable, Sendable {
    enum Section: CaseIterable, Hashable, Sendable {
        case overview, decisions, actionItems, questions

        func heading(in language: SpokenLanguage) -> String {
            switch self {
            case .overview: language.pick("Resumo", "Summary", "Resumen")
            case .decisions: language.pick("Decisões", "Decisions", "Decisiones")
            case .actionItems: language.pick("Tarefas", "Action items", "Tareas")
            case .questions: language.pick("Perguntas em aberto", "Open questions", "Preguntas abiertas")
            }
        }

        fileprivate func empty(in language: SpokenLanguage) -> String {
            switch self {
            case .overview: language.pick("Sem resumo.", "No summary.", "Sin resumen.")
            case .decisions: language.pick("Nenhuma decisão registrada.", "No decisions recorded.", "Ninguna decisión registrada.")
            case .actionItems: language.pick("Nenhuma tarefa registrada.", "No action items recorded.", "Ninguna tarea registrada.")
            case .questions: language.pick("Nenhuma pergunta em aberto.", "No open questions.", "Ninguna pregunta abierta.")
            }
        }

        /// Models rename headings; these are the names seen in the three languages.
        fileprivate static func matching(_ heading: String) -> Section? {
            let words = SpeechText.normalized(heading)
            func has(_ options: String...) -> Bool { options.contains { words.contains($0) } }
            if has("pergunt", "question", "pregunt", "duvida", "pendenc", "pendient", "em aberto") { return .questions }
            if has("tarefa", "action", "tarea", "acoes", "acao", "acciones", "proximos passos", "next steps", "to do", "todo", "task") { return .actionItems }
            if has("decis") { return .decisions }
            if has("resum", "summary", "overview", "visao geral", "sintese") { return .overview }
            return nil
        }
    }

    private(set) var lines: [Section: [String]] = [:]

    /// Reads what the model wrote. Text under unknown headings stays in the section it was found in.
    init(markdown: String) {
        var section = Section.overview
        for line in Self.withoutFence(markdown).split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let heading = Self.heading(trimmed) {
                if let match = Section.matching(heading.text) {
                    section = match
                } else if heading.level > 1 {
                    // A topic of the model's own, such as "Orçamento".
                    if heading.level == 2 { section = .overview }
                    lines[section, default: []].append("### " + heading.text)
                }
                continue
            }
            lines[section, default: []].append(trimmed.isEmpty ? "" : String(line).trimmingTrailingSpaces())
        }
        for section in Section.allCases { lines[section] = Self.cleaned(lines[section] ?? [], section: section) }
    }

    var isEmpty: Bool { lines.values.allSatisfy(\.isEmpty) }

    func markdown(in language: SpokenLanguage) -> String {
        Section.allCases.map { section in
            let content = lines[section] ?? []
            return "## \(section.heading(in: language))\n" + (content.isEmpty ? section.empty(in: language) : content.joined(separator: "\n"))
        }.joined(separator: "\n\n")
    }

    // MARK: Parsing

    private static func withoutFence(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("```"), let firstBreak = text.firstIndex(of: "\n") else { return text }
        let body = text[text.index(after: firstBreak)...]
        return body.range(of: "```", options: .backwards).map { String(body[..<$0.lowerBound]) } ?? String(body)
    }

    private static func heading(_ line: String) -> (level: Int, text: String)? {
        let level = line.prefix { $0 == "#" }.count
        if (1...6).contains(level), line.dropFirst(level).first?.isWhitespace == true {
            return (level, strip(String(line.dropFirst(level))))
        }
        // "**Decisões**" alone in a line.
        if line.hasPrefix("**"), line.trimmingCharacters(in: CharacterSet(charactersIn: ": ")).hasSuffix("**"), line.count < 60,
           Section.matching(line) != nil {
            return (2, strip(line))
        }
        return nil
    }

    private static func strip(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: "*_:# \t"))
    }

    private static func cleaned(_ lines: [String], section: Section) -> [String] {
        var result: [String] = []
        for line in lines {
            if line.isEmpty, result.last?.isEmpty ?? true { continue }
            result.append(section == .actionItems ? asTask(line) : line)
        }
        while result.last?.isEmpty == true { result.removeLast() }
        let said = result.filter { !$0.isEmpty }
        return section != .overview && said.count == 1 && meansNothing(said[0]) ? [] : result
    }

    /// Every action item is a checkbox.
    private static func asTask(_ line: String) -> String {
        let indent = line.prefix { $0 == " " }
        let body = line.dropFirst(indent.count)
        guard let match = body.prefixMatch(of: /(?:[-*•]|\d{1,2}[.)])\s+(\[[ xX]\]\s*)?/) else { return line }
        return indent + "- " + (match.output.1.map { $0.contains(/[xX]/) ? "[x] " : "[ ] " } ?? "[ ] ") + body[match.range.upperBound...]
    }

    /// "Nenhuma decisão.", "None", "N/A". Not "Nenhuma mudança no escopo", which is a decision.
    private static func meansNothing(_ line: String) -> Bool {
        let words = SpeechText.normalized(line)
        guard !words.isEmpty else { return true }
        guard words.count < 90 else { return false }
        return words.wholeMatch(of: /n a|none|nenhuma?|ningun[ao]?|nada|nothing/) != nil
            || words.prefixMatch(of: /(nenhuma?|ninguna?|sem|sin) (decis|taref|tarea|acao|acoes|pergunt|pregunt|duvida|penden|item|itens|questao)/) != nil
            || words.prefixMatch(of: /no (decision|action|task|open|question|pending|item|hay|se )/) != nil
            || words.prefixMatch(of: /none (were|was|recorded|identified|mentioned|noted)/) != nil
            || words.prefixMatch(of: /(nao (houve|ha|foram?|existem?)|nada foi|nothing was) .*(decis|decid|taref|pergunt|penden|registr|defini|record|action|question)/) != nil
    }
}

private extension String {
    func trimmingTrailingSpaces() -> String {
        var text = self
        while text.last?.isWhitespace == true { text.removeLast() }
        return text
    }
}
