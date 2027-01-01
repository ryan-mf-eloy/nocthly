import Foundation

/// A way of doing something that the person taught the assistant: a folder with a `SKILL.md`, as in the open Agent Skills format.
/// Only its name and description are always known to the model. The rest is read when it is about to be used.
public struct Skill: Hashable, Identifiable, Sendable {
    public enum Place: String, CaseIterable, Sendable {
        /// Written or added here.
        case own
        /// `~/.agents/skills`, which several programs share.
        case agents
        /// `~/.claude/skills`.
        case claude
    }

    /// The limits of the format.
    public static let longestName = 64
    public static let longestDescription = 1_024

    /// The place and the folder in it.
    public var id: String { "\(place.rawValue)/\(folder.lastPathComponent)" }
    /// What the model calls it, e.g. "weekly-report".
    public var name: String
    /// As the person wrote it. `nil` shows the name.
    public var title: String?
    /// What it does and when to use it.
    public var about: String
    public var folder: URL
    public var place: Place
    /// The model knows that it exists.
    public var isOn: Bool

    public init(name: String, title: String? = nil, about: String, folder: URL, place: Place = .own, isOn: Bool = true) {
        self.name = name
        self.title = title
        self.about = about
        self.folder = folder
        self.place = place
        self.isOn = isOn
    }

    public var displayName: String {
        if let title, !title.isEmpty { return title }
        let words = name.replacing("-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// "Relatório semanal" becomes "relatorio-semanal".
    public static func name(from title: String) -> String {
        let plain = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).lowercased()
        let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return String(words.joined(separator: "-").prefix(longestName)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
}

/// Everything of a skill, to be read or changed.
public struct SkillText: Hashable, Sendable {
    public var title: String
    public var about: String
    public var instructions: String
    /// What else is in its folder, by its path there.
    public var files: [String]

    public init(title: String = "", about: String = "", instructions: String = "", files: [String] = []) {
        self.title = title
        self.about = about
        self.instructions = instructions
        self.files = files
    }
}

public enum SkillProblem: Error, Hashable, Sendable {
    /// There is no `SKILL.md` in it.
    case notASkill
    /// Nothing says when to use it.
    case noDescription
    case missing
    /// It is not text, or there is too much of it.
    case unreadable
    case tooLarge
}

public protocol SkillsService: Sendable {
    /// Every one that was found, the person's own first.
    func skills() async -> [Skill]
    func text(of skill: Skill) async throws -> SkillText
    /// A text file of its folder.
    func file(_ path: String, of skill: Skill) async throws -> String
    /// Keeps a copy of a folder with a `SKILL.md`, of a folder with several of them, or of a Markdown file. Returns those that came.
    @discardableResult func add(_ url: URL) async throws -> [Skill]
    /// - Parameter skill: the one it replaces. `nil` for a new one.
    @discardableResult func save(_ text: SkillText, replacing skill: Skill?) async throws -> Skill
    /// Only of the person's own.
    func delete(_ skill: Skill) async throws
    func changes() -> AsyncStream<Void>
}

extension SkillsService {
    /// Those the model may use. Of two with the same name, the person's own.
    public func active() async -> [Skill] {
        var names: Set<String> = []
        return await skills().filter { $0.isOn && names.insert($0.name).inserted }
    }
}

extension SkillProblem: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notASkill: L("Não há um SKILL.md aí.", "There is no SKILL.md there.")
        case .noDescription: L("Falta dizer quando usar.", "It does not say when to use it.")
        case .missing: L("Não está mais onde estava.", "It is no longer where it was.")
        case .unreadable: L("Não deu para ler.", "It could not be read.")
        case .tooLarge: L("É grande demais.", "It is too large.")
        }
    }
}
