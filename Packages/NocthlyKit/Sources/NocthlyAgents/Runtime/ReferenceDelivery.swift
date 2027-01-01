import Foundation
import NocthlyCore

/// What the model gets of what a question points to. It is read by the same tools the model has, within the same project, so a
/// mention reaches nothing that the conversation could not reach.
struct ReferenceDelivery {
    private static let longest = 30_000
    private static let longestTogether = 90_000

    let tools: ToolHub
    let projects: any ProjectsRepository
    let skills: (any SkillsService)?

    func text(for references: [MessageReference], in scope: ToolScope) async -> String {
        var sections: [String] = [], left = Self.longestTogether
        for reference in references {
            let text = UntrustedText.prefix(await content(of: reference, in: scope), min(Self.longest, max(left, 0)))
            left -= text.count
            sections.append(text.isEmpty ? Self.mention(reference) : Self.mention(reference) + "\n" + text)
        }
        return sections.joined(separator: "\n\n")
    }

    /// For the questions of before, whose content is not at hand any more.
    static func mention(_ reference: MessageReference) -> String {
        let name = "\"\(reference.mention)\" in the message is"
        switch reference.kind {
        case .note: return "\(name) the person's note \(reference.target)."
        case .meeting: return "\(name) the meeting \(reference.target)."
        case .event: return "\(name) an event of the person's calendar."
        case .project: return "\(name) the person's project \(reference.target)."
        case .skill: return "\(name) the person's skill \(reference.target). Follow it."
        case .connection:
            let account = reference.detail.isEmpty ? "" : ", account \(reference.detail)"
            return "\(name) a connected service\(account). Use its tools for this, and no other service in its place."
        }
    }

    private func content(of reference: MessageReference, in scope: ToolScope) async -> String {
        switch reference.kind {
        case .note: return await read("notes_read", ["id": .string(reference.target)], in: scope)
        case .meeting: return await read("meetings_search", ["id": .string(reference.target)], in: scope)
        case .event: return reference.facts.map { UntrustedText.wrap($0, source: "calendar_events") } ?? ""
        case .connection: return ""
        case .project: return await project(reference.target, in: scope)
        case .skill:
            guard let skills, let skill = await skills.active().first(where: { $0.name == reference.target }) else { return "" }
            return (try? await SkillTool.text(of: skill, skills)) ?? ""
        }
    }

    private func read(_ tool: String, _ arguments: JSONValue, in scope: ToolScope) async -> String {
        let result = await tools.run(ToolCall(id: UUID().uuidString, name: tool, arguments: arguments), in: scope)
        return UntrustedText.wrap(result.text, source: tool)
    }

    /// What it is about, and what there is in it to read next.
    private func project(_ id: String, in scope: ToolScope) async -> String {
        guard let id = UUID(uuidString: id), scope.project == nil || scope.project?.id == id, let project = try? await projects.project(id: id) else { return "" }
        var inside = scope
        inside.project = ToolProject(project)
        let context = project.context.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            context.isEmpty ? "" : "What the person wrote about it:\n\(context)",
            "Its latest notes:\n" + (await read("notes_search", [:], in: inside)), "Its latest meetings:\n" + (await read("meetings_search", [:], in: inside)),
        ].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
