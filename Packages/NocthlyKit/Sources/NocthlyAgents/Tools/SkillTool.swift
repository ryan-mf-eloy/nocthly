import Foundation
import NocthlyCore

/// How the model reads a skill of the person. What is in one is their instructions, and so it is not marked as coming from outside. It
/// gives no permission either: what a skill asks for goes through the same approvals.
enum SkillTool {
    static let name = "skill_read"
    private static let longest = 60_000

    static var descriptor: ToolDescriptor {
        ToolDescriptor(
            name: name, title: L("Usar skill", "Use skill"),
            description: "Returns the instructions of one of the person's skills, or one of the files they mention. Read it before doing what the skill is for.",
            inputSchema: [
                "type": "object", "additionalProperties": false, "required": ["name"],
                "properties": [
                    "name": ["type": "string", "description": "The skill's name."],
                    "file": ["type": "string", "description": "The path of a file of the skill. Leave out for its instructions."],
                ],
            ], access: .read
        )
    }

    static func run(_ call: ToolCall, _ skills: any SkillsService) async -> ToolResult {
        let name = call.arguments["name"]?.stringValue ?? "", path = call.arguments["file"]?.stringValue ?? ""
        guard let skill = await skills.active().first(where: { $0.name == name || $0.displayName == name }) else {
            return .text("There is no skill named \"\(name)\".", callID: call.id, isError: true)
        }
        do {
            return .text(path.isEmpty ? try await text(of: skill, skills) : trimmed(try await skills.file(path, of: skill)), callID: call.id)
        } catch {
            return .text("It could not be read: \(error.localizedDescription)", callID: call.id, isError: true)
        }
    }

    static func text(of skill: Skill, _ skills: any SkillsService) async throws -> String {
        let text = try await skills.text(of: skill)
        let files = text.files.isEmpty ? "" : """


            Its files, which skill_read opens by their path when they are text (nothing here can run them): \(text.files.prefix(60).joined(separator: ", "))
            """
        return "Skill \"\(skill.name)\", from the person:\n\n" + trimmed(text.instructions) + files
    }

    private static func trimmed(_ text: String) -> String {
        text.count <= longest ? text : String(text.prefix(longest)) + "\n[The rest was left out: it is too long.]"
    }

    /// What a turn says of a result of this tool, where others would be marked.
    static func isTrusted(_ result: ToolResult, of name: String?) -> Bool { name == Self.name && !result.isError }
}
