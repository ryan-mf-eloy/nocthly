import Foundation
import NocthlyCore
@testable import NocthlyFiles
import Testing

@Suite struct SkillTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "skills-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var own: URL { root.appending(path: "own", directoryHint: .isDirectory) }
    private let choices = MutexBox<[String: Bool]>([:])
    private var library: SkillLibrary { SkillLibrary(folder: own, home: root.appending(path: "home")) { [choices] in choices.withLock { $0 } } }

    private func put(_ text: String, _ path: String) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func clean() { try? FileManager.default.removeItem(at: root) }

    @Test func readsWhatPeopleWrite() throws {
        let file = try SkillFile("""
            ---
            name: weekly-report
            description: >
              Writes the week: what was done,
              and what is late.
            license: MIT
            metadata:
              author: ana
              title: 'Relatório "da" semana'
            allowed-tools:
              - Read
            ---

            # Steps
            One.
            """, folder: "x")
        #expect(file.name == "weekly-report" && file.title == "Relatório \"da\" semana")
        #expect(file.about == "Writes the week: what was done, and what is late." && file.instructions == "# Steps\nOne.")
        // Changing it here loses nothing of what this app does not use.
        let again = try SkillFile(file.text, folder: "x")
        #expect(again == file)
        for line in ["license: MIT", "  author: ana", "  - Read"] { #expect(file.text.contains(line), "\(line)") }
    }

    @Test func withoutSayingWhenItIsNotASkill() {
        #expect(throws: SkillProblem.noDescription) { try SkillFile("# Just a text", folder: "x") }
        #expect(throws: SkillProblem.noDescription) { try SkillFile("---\nname: a\n---\nText", folder: "x") }
    }

    @Test func thoseOfOtherAppsOnlyCountWhenTurnedOn() async throws {
        defer { clean() }
        try put("---\ndescription: Designs\n---\nDo.", "home/.claude/skills/design/SKILL.md")
        try put("---\ndescription: Nested\n---\nDo.", "home/.agents/skills/group/minutes/SKILL.md")
        _ = try await library.save(SkillText(title: "Minha", about: "Quando", instructions: "Faça"), replacing: nil)
        let all = await library.skills()
        #expect(all.map(\.name) == ["minha", "minutes", "design"] && all.map(\.isOn) == [true, false, false])
        choices.withLock { $0 = ["claude/design": true, "own/minha": false] }
        #expect(await library.active().map(\.name) == ["design"])
        // They are not ours to delete.
        try await library.delete(all[2])
        #expect(await library.skills().count == 3)
    }

    @Test func writesChangesAndDeletes() async throws {
        defer { clean() }
        let first = try await library.save(SkillText(title: "Relatório Semanal", about: "No fim da semana", instructions: "1. Comece"), replacing: nil)
        #expect(first.name == "relatorio-semanal" && first.displayName == "Relatório Semanal")
        let second = try await library.save(SkillText(title: "Relatório semanal", about: "Outro", instructions: "2"), replacing: nil)
        #expect(second.id != first.id, "one does not take the place of another")
        try put("dados", "own/relatorio-semanal/modelo.md")
        let changed = try await library.save(SkillText(title: "Resumo", about: "Sempre", instructions: "3"), replacing: first)
        #expect(changed.id == first.id)
        let text = try await library.text(of: changed)
        #expect(text == SkillText(title: "Resumo", about: "Sempre", instructions: "3", files: ["modelo.md"]))
        #expect(try await library.file("modelo.md", of: changed) == "dados")
        try await library.delete(changed)
        #expect(await library.skills().map(\.id) == [second.id])
    }

    @Test func nothingOutsideItsFolderIsRead() async throws {
        defer { clean() }
        try put("segredo", "own/secret.txt")
        let skill = try await library.save(SkillText(title: "A", about: "B", instructions: "C"), replacing: nil)
        try FileManager.default.createSymbolicLink(at: skill.folder.appending(path: "link.txt"), withDestinationURL: own.appending(path: "secret.txt"))
        for path in ["../secret.txt", "link.txt", "/etc/hosts", ""] {
            await #expect(throws: (any Error).self, "\(path)") { try await library.file(path, of: skill) }
        }
        #expect(try await library.text(of: skill).files.isEmpty)
    }

    @Test func addsAFolderWithSeveralAndACopyOfEach() async throws {
        defer { clean() }
        try put("---\nname: one\ndescription: First\n---\nDo.", "pack/skills/one/SKILL.md")
        try put("template", "pack/skills/one/assets/model.txt")
        try put("---\nname: two\ndescription: Second\n---\nDo.", "pack/skills/two/SKILL.md")
        let added = try await library.add(root.appending(path: "pack"))
        #expect(added.map(\.name) == ["one", "two"])
        try FileManager.default.removeItem(at: root.appending(path: "pack"))
        #expect(try await library.file("assets/model.txt", of: added[0]) == "template")
        try put("---\ndescription: Alone\n---\nDo.", "Solta aqui.md")
        #expect(try await library.add(root.appending(path: "Solta aqui.md")).map(\.name) == ["solta-aqui"])
        try put("nothing", "empty/readme.txt")
        await #expect(throws: SkillProblem.notASkill) { try await library.add(root.appending(path: "empty")) }
    }

    @Test func opensThePackageTheyArePassedAroundIn() async throws {
        defer { clean() }
        let package = ZipBuilder([
            "Pack/SKILL.md": "---\nname: pack\ndescription: From a file\n---\nDo.", "Pack/Assets/A.txt": "a", "../../escaped.txt": "no",
        ]).data
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appending(path: "pack.skill")
        try package.write(to: url)
        let added = try await library.add(url)
        #expect(added.map(\.name) == ["pack"])
        #expect(try await library.file("Assets/A.txt", of: added[0]) == "a")
        #expect(!FileManager.default.fileExists(atPath: FileManager.default.temporaryDirectory.deletingLastPathComponent().appending(path: "escaped.txt").path))
    }
}
