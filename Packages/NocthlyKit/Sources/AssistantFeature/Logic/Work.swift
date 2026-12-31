import Foundation
import NocthlyCore

/// What happened between two stretches of an answer: thinking and tools, told in one line.
nonisolated struct Work: Hashable, Sendable {
    enum Step: Hashable, Identifiable, Sendable {
        case reasoning(id: Int, text: String)
        case tool(ToolActivity)

        var id: String {
            switch self {
            case .reasoning(let id, _): "reasoning-\(id)"
            case .tool(let tool): tool.id
            }
        }
    }

    var steps: [Step] = []

    var tools: [ToolActivity] { steps.compactMap { if case .tool(let tool) = $0 { tool } else { nil } } }

    /// Where it went, in the order it went there. What was not allowed was never reached.
    var sources: [ToolService] {
        tools.filter { $0.state != .notAllowed }.map(\.service).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Everything it reached has a drawing of its own, which begins with the mark and the name of the service, or a line
    /// that says what is remembered.
    var isDrawn: Bool {
        let reached = tools.filter { $0.state != .notAllowed }
        return !reached.isEmpty && reached.allSatisfy { $0.widget != nil || $0.memoryChange != nil }
    }

    /// The one to talk about now.
    var active: ToolActivity? { tools.last { $0.state == .waiting } ?? tools.last { $0.state == .running } }

    /// What did not go as asked, in words. Empty when all went well.
    var problems: String {
        func count(_ state: ToolActivity.State) -> Int { tools.count { $0.state == state } }
        return [
            (count(.failed), L("falhou", "failed"), L("falharam", "failed")),
            (count(.notAllowed), L("não permitida", "not allowed"), L("não permitidas", "not allowed")),
            (count(.cancelled), L("interrompida", "stopped"), L("interrompidas", "stopped")),
        ]
        .filter { $0.0 > 0 }.map { "\($0.0) \($0.0 == 1 ? $0.1 : $0.2)" }.joined(separator: ", ")
    }
}

extension Turn {
    /// The blocks as they are read: text, and between texts what was done to write them.
    nonisolated struct Section: Hashable, Identifiable, Sendable {
        enum Content: Hashable, Sendable {
            case work(Work)
            case answer(String)
        }

        /// Of its first block, so it stays while the section grows.
        let id: Int
        var content: Content
    }

    nonisolated var sections: [Section] {
        blocks.reduce(into: []) { sections, block in
            let steps: [Work.Step]
            switch block.content {
            case .answer(let text): return sections.append(Section(id: block.id, content: .answer(text)))
            case .reasoning(let text): steps = [.reasoning(id: block.id, text: text)]
            case .tools(let tools): steps = tools.map(Work.Step.tool)
            }
            if case .work(let before)? = sections.last?.content {
                sections[sections.count - 1].content = .work(Work(steps: before.steps + steps))
            } else {
                sections.append(Section(id: block.id, content: .work(Work(steps: steps))))
            }
        }
    }
}
