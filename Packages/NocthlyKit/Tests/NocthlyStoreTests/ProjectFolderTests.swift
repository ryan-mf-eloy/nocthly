import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

/// The folders of projects among the ones of meetings.
struct ProjectFolderTests {
    private let desk: Desk
    init() throws { desk = try Desk() }

    private var folder: String { "Mac/Reuniões" }
    private func manifest() throws -> ExportManifest { ExportManifest(contentsOf: desk.app.url.appending(path: MeetingExporter.fileName)) }
    /// Nothing is left to do, neither now nor after a restart.
    private func isSettled() async throws -> Bool {
        let folders = desk.folders(), files = desk.files
        let again = try await desk.exporter.sync(), later = try await desk.restarted().sync()
        return again == .init() && later == .init() && desk.folders() == folders && desk.files == files
    }

    // MARK: What happens in the app

    @Test func eachProjectHasItsFolder() async throws {
        try await desk.meeting("Solta")
        try await desk.project("Acme", with: try await desk.meeting("Kickoff"), try await desk.meeting("Revisão", day: 1))
        try await desk.project("Vazio")
        #expect(try await desk.exporter.sync().written == 3)
        #expect(desk.folders() == ["Acme/Kickoff", "Acme/Revisão", "Solta"])
        #expect(!desk.home.exists("\(folder)/Vazio"))
        #expect(try await isSettled())
    }

    @Test func aMeetingFollowsItsProject() async throws {
        let meeting = try await desk.meeting("Kickoff")
        try await desk.image("a.png", at: 60, of: meeting)
        try await desk.exporter.sync()
        try desk.home.write("Contrato", to: "\(folder)/\(day(meeting)) Kickoff/Contrato.pdf")

        let acme = try await desk.project("Acme", with: meeting), beta = try await desk.project("Beta")
        #expect(try await desk.exporter.sync().written == 0)
        #expect(desk.folders() == ["Acme/Kickoff"])
        try await desk.put(meeting, in: beta)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Beta/Kickoff"] && !desk.home.exists("\(folder)/Acme"))
        try await desk.put(meeting, in: nil)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Kickoff"] && !desk.home.exists("\(folder)/Beta"))
        // Together with a change of the meeting itself.
        var renamed = meeting
        renamed.title = "Início"
        try await desk.meetings.save(renamed)
        try await desk.put(meeting, in: acme)
        #expect(try await desk.exporter.sync().written == 1)
        #expect(desk.folders() == ["Acme/Início"])

        #expect(desk.files.count == 4 && desk.file("Contrato.pdf") != nil)
        #expect(try await isSettled())
    }

    @Test func aProjectWithAnotherNameTakesItsFolderAlong() async throws {
        let acme = try await desk.project("Acme", with: try await desk.meeting("Kickoff"), try await desk.meeting("Revisão", day: 1))
        try await desk.exporter.sync()
        try desk.home.write("Contrato", to: "\(folder)/Acme/Contrato.pdf")
        try await desk.rename(acme, "Acme Brasil")
        #expect(try await desk.exporter.sync().written == 0)
        #expect(desk.folders() == ["Acme Brasil", "Acme Brasil/Kickoff", "Acme Brasil/Revisão"])
        #expect(!desk.home.exists("\(folder)/Acme"))
        #expect(try await isSettled())
        // The disk of most Macs takes both for the same.
        try await desk.rename(acme, "ACME BRASIL")
        #expect(try await isSettled())
        #expect(desk.home.exists("\(folder)/Acme Brasil"))
    }

    @Test func theMeetingsOfADeletedProjectStay() async throws {
        let acme = try await desk.project("Acme", with: try await desk.meeting("Kickoff"))
        let beta = try await desk.project("Beta", with: try await desk.meeting("Revisão"))
        try await desk.exporter.sync()
        try desk.home.write("Contrato", to: "\(folder)/Beta/Contrato.pdf")
        try await desk.delete(acme)
        try await desk.delete(beta)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Beta", "Kickoff", "Revisão"])
        #expect(!desk.home.exists("\(folder)/Acme"))
        #expect(try desk.home.read("\(folder)/Beta/Contrato.pdf") == "Contrato")
        #expect(try manifest().projects.isEmpty)
        #expect(try await isSettled())
    }

    @Test func twoProjectsCanHaveTheSameName() async throws {
        let one = try await desk.meeting("Um"), two = try await desk.meeting("Dois", day: 1), three = try await desk.meeting("Três", day: 2)
        let first = try await desk.project("Acme/BR", with: one)
        try await desk.exporter.sync()
        let second = try await desk.project("Acme:BR", with: two)
        let third = try await desk.project("acme-br", with: three)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Acme-BR 2/Dois", "Acme-BR/Um", "acme-br 3/Três"] || desk.folders() == ["Acme-BR 3/Dois", "Acme-BR/Um", "acme-br 2/Três"])
        #expect(try await isSettled())
        // Each keeps its own from there on.
        try await desk.rename(first, "Outra")
        try await desk.rename(third, "Outra")
        try await desk.delete(second)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Dois", "Outra 2/Três", "Outra/Um"] || desk.folders() == ["Dois", "Outra 2/Um", "Outra/Três"])
        #expect(try await isSettled())
    }

    @Test func aProjectCanBeCalledLikeAMeeting() async throws {
        let meeting = try await desk.meeting("Kickoff")
        try await desk.exporter.sync()
        let name = "\(day(meeting)) Kickoff", project = try await desk.project(name, with: try await desk.meeting("Outra", day: 1))
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Kickoff", "Kickoff 2/Outra"])
        // And the meeting can go into it.
        try await desk.put(meeting, in: project)
        try await desk.exporter.sync()
        #expect(desk.home.exists("\(folder)/\(name) 2/\(name)") && !desk.home.exists("\(folder)/\(name)"))
    }

    @Test(arguments: [
        ("Vendas / Suporte: 2026.", "Vendas - Suporte- 2026"), ("..oculto", "oculto"), ("🚀 Lançamento 👩‍👩‍👧", "🚀 Lançamento 👩‍👩‍👧"),
        ("../../Fora", "-..-Fora"), (String(repeating: "ã", count: 300), String(repeating: "ã", count: 50)),
    ])
    func everyNameGivesAFolder(name: String, expected: String) async throws {
        try await desk.project(name, with: try await desk.meeting(String(repeating: "T", count: 400)))
        #expect(try await desk.exporter.sync().failures.isEmpty)
        #expect(desk.files.count == 2 && desk.files.allSatisfy { $0.hasPrefix("\(folder)/\(expected)/") })
        #expect(try await isSettled())
    }

    @Test func aNameWithNothingToWriteGivesAFolderToo() async throws {
        try await desk.project("...", with: try await desk.meeting("Kickoff"))
        try await desk.exporter.sync()
        #expect(desk.folders() == ["\(L("Projeto", "Project"))/Kickoff"])
    }

    @Test func itFollowsProjectsByItself() async throws {
        let acme = try await desk.project("Acme", with: try await desk.meeting("Kickoff"))
        await desk.exporter.start()
        for _ in 0..<5_000 where desk.files.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        try await desk.rename(acme, "Beta")
        for _ in 0..<5_000 where desk.folders() != ["Beta/Kickoff"] { try await Task.sleep(for: .milliseconds(5)) }
        #expect(desk.folders() == ["Beta/Kickoff"])
        await desk.exporter.stop()
    }

    // MARK: What the person does

    @Test func aFolderWithTheNameOfTheProjectIsUsedAndStays() async throws {
        try desk.home.write("Contrato", to: "\(folder)/Acme/Contrato.pdf")
        let meeting = try await desk.meeting("Kickoff"), acme = try await desk.project("Acme", with: meeting)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Acme", "Acme/Kickoff"])
        // It is theirs: neither its name changes nor it goes away.
        try await desk.rename(acme, "Beta")
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Acme", "Acme/Kickoff"])
        try FileManager.default.removeItem(at: desk.home.url.appending(path: "\(folder)/Acme/Contrato.pdf"))
        try await desk.delete(acme)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Kickoff"] && desk.home.exists("\(folder)/Acme"))
        #expect(try await isSettled())
    }

    /// Neither one that was there for something else, nor one made again under the same name.
    @Test func anEmptyFolderOfThePersonStays() async throws {
        let meeting = try await desk.meeting("Kickoff"), acme = try await desk.project("Acme", with: meeting), root = desk.home.url.appending(path: folder)
        try await desk.exporter.sync()
        try FileManager.default.createDirectory(at: root.appending(path: "Importantes"), withIntermediateDirectories: true)
        try desk.take("Acme/\(day(meeting)) Kickoff", to: "Importantes/\(day(meeting)) Kickoff")
        try FileManager.default.removeItem(at: root.appending(path: "Acme"))
        try await desk.put(try await desk.meeting("Revisão", day: 1), in: acme)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Importantes/Kickoff", "Importantes/Revisão"])
        try await desk.delete(acme)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Kickoff", "Revisão"] && desk.home.exists("\(folder)/Importantes"))

        let beta = try await desk.project("Beta", with: meeting)
        try await desk.exporter.sync()
        let old = SafeFile.number(of: root.appending(path: "Beta"))
        try desk.take("Beta/\(day(meeting)) Kickoff", to: "\(day(meeting)) Kickoff")
        try desk.take("Beta", to: "Velha")
        try FileManager.default.createDirectory(at: root.appending(path: "Beta"), withIntermediateDirectories: true)
        #expect(old != nil && old != SafeFile.number(of: root.appending(path: "Beta")))
        try await desk.delete(beta)
        try await desk.exporter.sync()
        #expect(desk.home.exists("\(folder)/Beta") && desk.folders() == ["Kickoff", "Revisão"])
    }

    @Test func aFileWithTheNameOfTheProjectStays() async throws {
        try desk.home.write("Lista", to: "\(folder)/Acme")
        try await desk.project("Acme", with: try await desk.meeting("Kickoff"))
        try await desk.exporter.sync()
        #expect(try desk.home.read("\(folder)/Acme") == "Lista")
        #expect(desk.folders() == ["", "Acme 2/Kickoff"])
    }

    @Test func aRenamedProjectFolderGoesOn() async throws {
        let first = try await desk.meeting("Kickoff"), acme = try await desk.project("Acme", with: first)
        try await desk.exporter.sync()
        try desk.take("Acme", to: "Cliente bom")
        try await desk.put(try await desk.meeting("Revisão", day: 1), in: acme)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Cliente bom/Kickoff", "Cliente bom/Revisão"])
        // The name is the person's now.
        try await desk.rename(acme, "Beta")
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Cliente bom/Kickoff", "Cliente bom/Revisão"])
        #expect(try await isSettled())
        // Renamed again, and seen for the first time with a change of a meeting in it.
        try desk.take("Cliente bom", to: "Cliente antigo")
        var changed = first
        changed.summary = "Novo resumo"
        try await desk.meetings.save(changed)
        try await desk.exporter.sync()
        try await desk.put(try await desk.meeting("Fim", day: 2), in: acme)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Cliente antigo/Fim", "Cliente antigo/Kickoff", "Cliente antigo/Revisão"])
        #expect(try desk.text("Kickoff/Not").contains("Novo resumo"))
    }

    @Test func aMeetingTakenElsewhereStaysThere() async throws {
        var meeting = try await desk.meeting("Kickoff")
        let acme = try await desk.project("Acme", with: meeting, try await desk.meeting("Revisão", day: 1))
        try await desk.exporter.sync()
        try desk.home.write("Lista", to: "\(folder)/Importantes/Lista.txt")
        try desk.take("Acme/\(day(meeting)) Kickoff", to: "Importantes/\(day(meeting)) Kickoff")

        meeting.summary = "Novo resumo"
        try await desk.meetings.save(meeting)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Acme/Revisão", "Importantes", "Importantes/Kickoff"])
        #expect(try desk.text("Kickoff/Not").contains("Novo resumo"))
        // The project goes on in its folder, and the meeting goes where the person puts it in the app.
        try await desk.rename(acme, "Beta")
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Beta/Revisão", "Importantes", "Importantes/Kickoff"])
        try await desk.put(meeting, in: nil)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Beta/Revisão", "Importantes", "Kickoff"])
        #expect(try await isSettled())
    }

    @Test func aMeetingUnderANameOfThePersonKeepsIt() async throws {
        let meeting = try await desk.meeting("Kickoff")
        try await desk.exporter.sync()
        try desk.take("\(day(meeting)) Kickoff", to: "O começo")
        try await desk.project("Acme", with: meeting)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Acme/O começo"])
    }

    @Test func whatThePersonDeletedDoesNotComeBack() async throws {
        let meeting = try await desk.meeting("Kickoff"), acme = try await desk.project("Acme", with: meeting)
        let beta = try await desk.project("Beta")
        try await desk.exporter.sync()
        try FileManager.default.removeItem(at: desk.home.url.appending(path: "\(folder)/Acme"))
        try await desk.rename(acme, "Acme Brasil")
        try await desk.exporter.sync()
        try await desk.put(meeting, in: beta)
        try await desk.exporter.sync()
        #expect(desk.files.isEmpty && !desk.home.exists("\(folder)/Acme Brasil") && !desk.home.exists("\(folder)/Beta"))
        #expect(try await isSettled())
        // Not even with the folder of all meetings.
        try FileManager.default.removeItem(at: desk.home.url.appending(path: folder))
        try await desk.put(meeting, in: acme)
        #expect(try await desk.exporter.sync() == .init())
        #expect(!desk.home.exists(folder))
        #expect(try await isSettled())
    }

    /// Two meetings of the same day and name, one of them deleted in the Finder.
    @Test func aNewMeetingDoesNotTakeTheFolderOfADeletedOne() async throws {
        var old = try await desk.meeting("Kickoff")
        try await desk.exporter.sync()
        try FileManager.default.removeItem(at: desk.home.url.appending(path: "\(folder)/\(day(old)) Kickoff"))
        try await desk.meeting("Kickoff", day: 0.001, summary: "A segunda")
        try await desk.exporter.sync()
        old.summary = "A primeira mudou"
        try await desk.meetings.save(old)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Kickoff", "Kickoff 2"] && desk.files.count == 4)
        #expect(try desk.text("Kickoff 2/Not").contains("A segunda") && desk.text("Kickoff/Not").contains("A primeira mudou"))
    }

    @Test func theViewOfTheFinderDoesNotKeepAFolder() async throws {
        let meeting = try await desk.meeting("Kickoff")
        try await desk.project("Acme", with: meeting)
        try await desk.exporter.sync()
        try desk.home.write("", to: "\(folder)/Acme/.DS_Store")
        try await desk.put(meeting, in: nil)
        try await desk.exporter.sync()
        #expect(!desk.home.exists("\(folder)/Acme"))
    }

    // MARK: When something is not there

    @Test func aDriveThatIsAwayIsWaitedFor() async throws {
        desk.use("\(Desk.drive)/Nocthly")
        let meeting = try await desk.meeting("Kickoff"), acme = try await desk.project("Acme", with: meeting)
        let beta = try await desk.project("Beta", with: try await desk.meeting("Revisão"))
        try await desk.exporter.sync()
        let drive = desk.home.url.appending(path: Desk.drive), away = desk.home.url.appending(path: "Away")
        try FileManager.default.moveItem(at: drive, to: away)

        // First only a name, then also a move.
        try await desk.rename(beta, "Beta 2027")
        #expect(try await desk.exporter.sync().missing.count == 1)
        try await desk.put(meeting, in: nil)
        try await desk.delete(acme)
        #expect(try await desk.exporter.sync().missing.count == 1)
        #expect(!FileManager.default.fileExists(atPath: drive.path))

        try FileManager.default.moveItem(at: away, to: drive)
        #expect(try await desk.exporter.sync() == .init())
        #expect(desk.folders(in: "\(Desk.drive)/Nocthly") == ["Beta 2027/Revisão", "Kickoff"])
        #expect(!desk.home.exists("\(Desk.drive)/Nocthly/Reuniões/Acme"))
    }

    /// The app may die after it moved a folder and before it wrote that down.
    @Test func anInterruptedMoveIsRecognised() async throws {
        let meeting = try await desk.meeting("Kickoff"), acme = try await desk.project("Acme", with: meeting)
        let file = desk.app.url.appending(path: MeetingExporter.fileName)
        try await desk.exporter.sync()
        let before = try Data(contentsOf: file)
        try await desk.rename(acme, "Beta")
        try await desk.exporter.sync()
        try before.write(to: file)
        try await desk.restarted().sync()
        #expect(desk.folders() == ["Beta/Kickoff"])
        // It still is the name the app gave.
        try await desk.rename(acme, "Gama")
        try await desk.restarted().sync()
        #expect(desk.folders() == ["Gama/Kickoff"])

        let settled = try Data(contentsOf: file)
        try await desk.put(meeting, in: nil)
        try await desk.restarted().sync()
        try settled.write(to: file)
        try await desk.restarted().sync()
        #expect(desk.folders() == ["Kickoff"] && desk.files.count == 2)
        #expect(try await desk.restarted().sync() == .init())
    }

    @Test func withoutTheManifestTheFoldersAreRecognised() async throws {
        let acme = try await desk.project("Acme", with: try await desk.meeting("Kickoff"), try await desk.meeting("Revisão", day: 1))
        let beta = try await desk.project("Beta", with: try await desk.meeting("Outra"))
        try await desk.exporter.sync()
        try desk.take("Beta", to: "Cliente bom")
        let files = desk.files
        try FileManager.default.removeItem(at: desk.app.url.appending(path: MeetingExporter.fileName))
        #expect(try await desk.restarted().sync().written == 3)
        #expect(desk.files == files)
        try await desk.rename(acme, "Acme Brasil")
        try await desk.rename(beta, "Beta Brasil")
        try await desk.restarted().sync()
        #expect(desk.folders() == ["Acme Brasil/Kickoff", "Acme Brasil/Revisão", "Cliente bom/Outra"])
    }

    @Test func aManifestFromBeforeThereWereProjectsIsRead() async throws {
        let meeting = try await desk.meeting("Kickoff")
        try await desk.exporter.sync()
        let file = desk.app.url.appending(path: MeetingExporter.fileName)
        var old = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(old.removeValue(forKey: "projects") != nil)
        try JSONSerialization.data(withJSONObject: old).write(to: file)
        let next = desk.restarted()
        #expect(try await next.sync() == .init())
        try await desk.project("Acme", with: meeting)
        #expect(try await next.sync().written == 0)
        #expect(desk.folders() == ["Acme/Kickoff"] && desk.files.count == 2)
    }

    // MARK: The general folder and erasing

    @Test func movingTheGeneralFolderTakesTheProjectsAlong() async throws {
        let first = try await desk.meeting("Kickoff"), acme = try await desk.project("Acme", with: first)
        let beta = try await desk.project("Beta", with: try await desk.meeting("Outra", day: 1))
        try await desk.meeting("Solta", day: 2)
        let third = try await desk.meeting("Com amigos", day: 3)
        try await desk.exporter.sync()
        try desk.take("Beta", to: "Cliente bom")
        try desk.home.write("Lista", to: "\(folder)/Importantes/Lista.txt")
        try desk.take("\(day(third)) Com amigos", to: "Importantes/\(day(third)) Com amigos")

        desk.use("\(Desk.drive)/Nocthly")
        let mover = StorageMover(database: desk.database, exporter: desk.exporter, mirror: nil) { [settings = desk.settings] in settings.withLock { $0 } }
        #expect(try await mover.move(from: desk.mac, to: desk.cloud) == 8)
        let cloud = "\(Desk.drive)/Nocthly"
        #expect(desk.folders(in: cloud) == ["Acme/Kickoff", "Cliente bom/Outra", "Importantes/Com amigos", "Solta"])
        #expect(desk.files.filter { $0.hasPrefix("Mac/") } == ["\(folder)/Importantes/Lista.txt"])
        #expect(!desk.home.exists("\(folder)/Acme") && !desk.home.exists("\(folder)/Cliente bom"))
        #expect(try await desk.exporter.sync() == .init())

        // They go on there as before.
        try await desk.rename(acme, "Acme Brasil")
        try await desk.rename(beta, "Beta Brasil")
        try await desk.put(try await desk.meeting("Nova", day: 4), in: beta)
        try await desk.exporter.sync()
        #expect(desk.folders(in: cloud) == ["Acme Brasil/Kickoff", "Cliente bom/Nova", "Cliente bom/Outra", "Importantes/Com amigos", "Solta"])
    }

    /// Changing the general folder without moving what is in it.
    @Test func aProjectCanBeInTwoGeneralFolders() async throws {
        let old = try await desk.meeting("Kickoff"), acme = try await desk.project("Acme", with: old)
        try await desk.exporter.sync()
        let cloud = "\(Desk.drive)/Nocthly"
        desk.use(cloud)
        try await desk.put(try await desk.meeting("Revisão", day: 1), in: acme)
        try await desk.exporter.sync()
        try await desk.rename(acme, "Beta")
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Beta/Kickoff"] && desk.folders(in: cloud) == ["Beta/Revisão"])
        try await desk.put(old, in: nil)
        try await desk.exporter.sync()
        #expect(desk.folders() == ["Kickoff"] && desk.folders(in: cloud) == ["Beta/Revisão"])
    }

    @Test func movingMeetsAFolderWithTheSameName() async throws {
        try await desk.project("Acme", with: try await desk.meeting("Kickoff"))
        try await desk.project("Acme", with: try await desk.meeting("Outra", day: 1))
        try await desk.exporter.sync()
        let cloud = "\(Desk.drive)/Nocthly"
        try desk.home.write("Contrato", to: "\(cloud)/Reuniões/Acme/Contrato.pdf")
        desk.use(cloud)
        _ = try await desk.exporter.move(from: desk.mac, to: desk.cloud)
        let folders = desk.folders(in: cloud)
        #expect(folders == ["Acme", "Acme 2/Kickoff", "Acme/Outra"] || folders == ["Acme", "Acme 2/Outra", "Acme/Kickoff"])
        #expect(try desk.home.read("\(cloud)/Reuniões/Acme/Contrato.pdf") == "Contrato")
        #expect(desk.folders().isEmpty)
    }

    @Test func erasingForgetsTheNames() async throws {
        try await desk.project("Projeto secreto", with: try await desk.meeting("Kickoff"))
        try await desk.exporter.sync()
        #expect(try desk.app.read(MeetingExporter.fileName).contains("secreto"))
        try await DataEraser(database: desk.database, exporter: desk.exporter).erase(.everything)
        // The files are the person's.
        #expect(desk.folders() == ["Projeto secreto/Kickoff"])
        let left = desk.app.exists(MeetingExporter.fileName) ? try desk.app.read(MeetingExporter.fileName) : ""
        #expect(!left.contains("secreto") && !left.contains("Kickoff"))
    }
}
