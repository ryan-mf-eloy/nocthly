import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

/// The app's data and a home with the person's folders, one of them in a drive.
final class Desk: Sendable {
    let app: TemporaryFolder, home: TemporaryFolder
    let database: NocthlyDatabase
    let meetings: MeetingStore
    let settings = MutexBox(AppSettings())
    let exporter: MeetingExporter

    static let drive = "Library/CloudStorage/Dropbox"

    init() throws {
        app = try TemporaryFolder()
        home = try TemporaryFolder()
        database = try NocthlyDatabase(folder: app.url)
        meetings = MeetingStore(database: database)
        // Folders that are there already keep their names, whatever the language of the test is.
        for folder in ["Mac", "\(Self.drive)/Nocthly"] {
            for area in ["Reuniões", "Capturas", "Notas"] {
                try FileManager.default.createDirectory(at: home.url.appending(path: "\(folder)/\(area)"), withIntermediateDirectories: true)
            }
        }
        let settings = settings
        settings.withLock { [root = home.url] in $0.storage.folder = root.appending(path: "Mac") }
        exporter = MeetingExporter(database: database, delay: .milliseconds(5)) { settings.withLock { $0 } }
    }

    func use(_ folder: String) { settings.withLock { [root = home.url] in $0.storage.folder = root.appending(path: folder) } }
    var mac: URL { home.url.appending(path: "Mac") }
    var cloud: URL { home.url.appending(path: "\(Self.drive)/Nocthly") }

    @discardableResult
    func meeting(_ title: String = "Revisão: lançamento", day: Double = 0, summary: String = "## Resumo\nVai na quinta.", isFinished: Bool = true) async throws -> Meeting {
        let meeting = Meeting(title: title, appName: "Zoom", startedAt: .day(day), endedAt: isFinished ? .day(day + 0.02) : nil, attendees: ["Marina"], summary: summary)
        try await meetings.save(meeting)
        try await meetings.append([
            TranscriptSegment(source: .others, speaker: "Marina", text: "Mostro o plano.", start: 3, end: 6),
            TranscriptSegment(source: .me, text: "Fechado.", start: 400, end: 402),
        ], to: meeting.id)
        return meeting
    }

    @discardableResult
    func image(_ name: String, at time: TimeInterval, of meeting: Meeting) async throws -> MeetingShot {
        try Data(name.utf8).write(to: meetings.folder(for: meeting.id).appending(path: name))
        let shot = MeetingShot(fileName: name, time: time)
        try await meetings.save(shot, in: meeting.id)
        return shot
    }

    // MARK: Projects

    @discardableResult
    func project(_ name: String, with meetings: Meeting...) async throws -> Project {
        let project = Project(name: name)
        try await ProjectStore(database: database).save(project)
        for meeting in meetings { try await put(meeting, in: project) }
        return project
    }
    func put(_ meeting: Meeting, in project: Project?) async throws {
        try await ProjectStore(database: database).assign(.meeting(meeting.id), to: project?.id)
    }
    func rename(_ project: Project, _ name: String) async throws {
        var project = project
        project.name = name
        try await ProjectStore(database: database).save(project)
    }
    func delete(_ project: Project) async throws { try await ProjectStore(database: database).delete(id: project.id) }

    /// The folders with files in the one of all meetings, without the day. "Acme/Revisão" for example.
    func folders(in root: String = "Mac") -> [String] {
        let root = "\(root)/Reuniões/"
        let folders = Set(files.filter { $0.hasPrefix(root) }.map { ($0.dropFirst(root.count) as NSString).deletingLastPathComponent })
        return folders.map { $0.replacing(#/\d{4}-\d{2}-\d{2} /#, with: "") }.sorted()
    }
    /// As the person does it in the Finder.
    func take(_ folder: String, to other: String, in root: String = "Mac") throws {
        let meetings = home.url.appending(path: "\(root)/Reuniões")
        try FileManager.default.moveItem(at: meetings.appending(path: folder), to: meetings.appending(path: other))
    }
    /// The app after a restart.
    func restarted() -> MeetingExporter { MeetingExporter(database: database) { [settings] in settings.withLock { $0 } } }

    /// Relative to the home.
    var files: [String] { home.files }
    func file(_ part: String, in folder: String = "") -> String? { files.first { $0.contains(part) && $0.hasPrefix(folder) } }
    func text(_ part: String) throws -> String { try home.read(try #require(file(part))) }
}

func day(_ meeting: Meeting) -> String { String(MeetingFolder.baseName(for: meeting).prefix(10)) }

struct MeetingExporterTests {
    private let desk: Desk
    init() throws { desk = try Desk() }

    @Test func writesTheMeetingWithItsImages() async throws {
        let meeting = try await desk.meeting()
        try await desk.image("a.png", at: 312, of: meeting)
        try await desk.image("b.png", at: 312.4, of: meeting)
        try await desk.meeting("Ainda em curso", isFinished: false)
        #expect(try await desk.exporter.sync().written == 1)

        let folder = "Mac/Reuniões/\(day(meeting)) Revisão- lançamento"
        #expect(desk.files.count == 4 && desk.files.allSatisfy { $0.hasPrefix(folder) })
        #expect(try desk.home.read("\(folder)/00h05m12.png") == "a.png")
        #expect(try desk.home.read("\(folder)/00h05m12 2.png") == "b.png")
        let notes = try desk.text("/Not")
        #expect(notes.contains("# Revisão: lançamento\n") && notes.contains("Vai na quinta.") && notes.contains("Marina"))
        #expect(notes.contains("![05:12](00h05m12.png)") && notes.contains("](00h05m12%202.png)"))
        let transcript = try desk.text("/Trans")
        let places = ["Mostro o plano.", "(00h05m12.png)", "Fechado."].compactMap { transcript.range(of: $0)?.lowerBound }
        #expect(places.count == 3 && places == places.sorted())
        // Nothing of the app's own goes to a folder that syncs.
        #expect(try permissions(of: desk.app.url.appending(path: MeetingExporter.fileName)) == 0o600)
        #expect(!desk.files.contains { $0.contains(".json") || $0.contains(".nocthly") })
    }

    @Test func nothingIsWrittenTwice() async throws {
        let meeting = try await desk.meeting()
        try await desk.image("a.png", at: 312, of: meeting)
        try await desk.exporter.sync()
        #expect(try await desk.exporter.sync() == MeetingExporter.Report())
        // Removed in the Finder: it only comes back with a change.
        try FileManager.default.removeItem(at: desk.mac.appending(path: "Reuniões"))
        #expect(try await desk.exporter.sync().written == 0)
        let next = MeetingExporter(database: desk.database) { [settings = desk.settings] in settings.withLock { $0 } }
        #expect(try await next.sync().written == 0)
        #expect(desk.files.isEmpty)
    }

    @Test func followsTheMeeting() async throws {
        var meeting = try await desk.meeting(summary: "")
        try await desk.meetings.save(MeetingInsight(kind: .actionItem, text: "Gravar o vídeo", owner: "Ana", time: 5), in: meeting.id)
        let shot = try await desk.image("a.png", at: 60, of: meeting)
        try await desk.image("b.png", at: 120, of: meeting)
        try await desk.exporter.sync()
        #expect(try desk.text("/Not").contains("- [ ] Gravar o vídeo (Ana)"))

        meeting.title = "Lançamento do beta"
        meeting.summary = "## Resumo\nPronto."
        try await desk.meetings.save(meeting)
        try await desk.meetings.deleteShot(id: shot.id, from: meeting.id)
        try await desk.exporter.sync()
        #expect(desk.files.count == 3 && desk.files.allSatisfy { $0.contains("\(day(meeting)) Lançamento do beta/") })
        #expect(desk.file("00h01m00.png") == nil)
        let notes = try desk.text("/Not")
        #expect(notes.contains("Pronto.") && !notes.contains("Gravar") && !notes.contains("00h01m00"))
        #expect(notes.contains("00h02m00.png"))
    }

    @Test func whatThePersonDidStays() async throws {
        var meeting = try await desk.meeting()
        let shot = try await desk.image("a.png", at: 60, of: meeting)
        try await desk.exporter.sync()
        let notes = try #require(desk.file("/Not")), folder = (notes as NSString).deletingLastPathComponent
        try desk.home.write("Minhas ideias", to: notes)
        try desk.home.write("Rabiscado", to: "\(folder)/00h01m00.png")
        try desk.home.write("Contrato", to: "\(folder)/Contrato.pdf")
        // Renamed in the Finder.
        try FileManager.default.moveItem(at: desk.home.url.appending(path: folder), to: desk.mac.appending(path: "Reuniões/Beta"))

        meeting.title = "Outro nome"
        meeting.summary = "Novo resumo"
        try await desk.meetings.save(meeting)
        try await desk.meetings.deleteShot(id: shot.id, from: meeting.id)
        // The only file that says whose folder it is was rewritten, so the meeting gets another one.
        try await desk.exporter.sync()
        #expect(try desk.home.read("Mac/Reuniões/Beta/\((notes as NSString).lastPathComponent)") == "Minhas ideias")
        #expect(try desk.home.read("Mac/Reuniões/Beta/Contrato.pdf") == "Contrato")
        #expect(try desk.home.read("Mac/Reuniões/Beta/00h01m00.png") == "Rabiscado")
        #expect(desk.files.contains { $0.contains("Outro nome/Not") })
    }

    @Test func anEditedFileIsNotOverwritten() async throws {
        var meeting = try await desk.meeting()
        try await desk.exporter.sync()
        let notes = try #require(desk.file("/Not"))
        try desk.home.write("Minhas ideias", to: notes)
        for text in ["Novo resumo", "Mais novo ainda"] {
            meeting.summary = text
            try await desk.meetings.save(meeting)
            try await desk.exporter.sync()
        }
        #expect(try desk.home.read(notes) == "Minhas ideias")
        #expect(desk.files.count == 3)
        #expect(try desk.text(" 2.md").contains("Mais novo ainda"))
    }

    @Test func aRenamedFolderIsFollowed() async throws {
        var meeting = try await desk.meeting()
        try await desk.exporter.sync()
        let folder = (try #require(desk.file("/Not")) as NSString).deletingLastPathComponent
        try FileManager.default.moveItem(at: desk.home.url.appending(path: folder), to: desk.mac.appending(path: "Reuniões/Beta"))
        meeting.summary = "Novo resumo"
        try await desk.meetings.save(meeting)
        try await desk.exporter.sync()
        #expect(desk.files.count == 2 && desk.files.allSatisfy { $0.hasPrefix("Mac/Reuniões/Beta/") })
        #expect(try desk.text("/Not").contains("Novo resumo"))
        meeting.title = "Título novo"
        try await desk.meetings.save(meeting)
        try await desk.exporter.sync()
        #expect(desk.files.allSatisfy { $0.hasPrefix("Mac/Reuniões/Beta/") })
    }

    @Test func withoutTheManifestItsFoldersAreRecognised() async throws {
        let meeting = try await desk.meeting()
        try await desk.image("a.png", at: 60, of: meeting)
        try await desk.exporter.sync()
        let before = desk.files
        try FileManager.default.removeItem(at: desk.app.url.appending(path: MeetingExporter.fileName))
        let next = MeetingExporter(database: desk.database) { [settings = desk.settings] in settings.withLock { $0 } }
        #expect(try await next.sync().written == 1)
        #expect(desk.files == before)
    }

    @Test func aDriveThatIsGoneIsWaitedFor() async throws {
        desk.use("\(Desk.drive)/Nocthly")
        let root = desk.home.url.appending(path: Desk.drive)
        try FileManager.default.removeItem(at: root)
        try await desk.meeting("Primeira")
        try await desk.meeting("Segunda", day: 1)
        let report = try await desk.exporter.sync()
        #expect(report.written == 0 && report.missing.count == 1)
        #expect(!FileManager.default.fileExists(atPath: root.path))

        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #expect(try await desk.exporter.sync().written == 2)
        #expect(desk.files.count == 4)
    }

    @Test func eachMeetingStaysWhereItIs() async throws {
        var meeting = try await desk.meeting("Primeira")
        try await desk.exporter.sync()
        desk.use("\(Desk.drive)/Nocthly")
        try await desk.meeting("Segunda", day: 1)
        meeting.summary = "Novo resumo"
        try await desk.meetings.save(meeting)
        #expect(try await desk.exporter.sync().written == 2)
        #expect(desk.files.count { $0.hasPrefix("Mac/") && $0.contains("Primeira") } == 2)
        #expect(desk.files.count { $0.hasPrefix(Desk.drive) && $0.contains("Segunda") } == 2)
    }

    @Test func turnedOffNothingIsWritten() async throws {
        desk.settings.withLock { $0.storage.keepsMeetings = false }
        try await desk.meeting()
        #expect(try await desk.exporter.sync() == MeetingExporter.Report())
        #expect(desk.files.isEmpty)
    }

    @Test func deletingInTheAppLeavesTheFolder() async throws {
        let meeting = try await desk.meeting("Segredo")
        try await desk.exporter.sync()
        try await desk.meetings.delete(id: meeting.id)
        try await desk.exporter.sync()
        #expect(desk.files.count == 2)
        #expect(!(try desk.app.read(MeetingExporter.fileName)).contains("Segredo"))

        try await desk.meeting("Outro segredo", day: 1)
        try await desk.exporter.sync()
        try await DataEraser(database: desk.database, exporter: desk.exporter).erase(.meetings)
        #expect(desk.files.count == 4)
        #expect(!(try desk.app.read(MeetingExporter.fileName)).contains("segredo"))
    }

    @Test func textOfOthersCannotFetchAnything() async throws {
        let meeting = try await desk.meeting("Título <img src=x>", summary: "![](https://evil.example/a.png) e 3 < 4 <script>alert(1)</script>")
        try await desk.meetings.append([TranscriptSegment(source: .others, text: "![[nota]] ![x](http://evil.example)", start: 9, end: 10)], to: meeting.id)
        try await desk.exporter.sync()
        for text in [try desk.text("/Not"), try desk.text("/Trans")] {
            #expect(!text.contains("![") && !text.contains("<img") && !text.contains("<script"))
        }
        #expect(try desk.text("/Not").contains("3 < 4"))
    }

    @Test func itWorksByItself() async throws {
        await desk.exporter.start()
        try await desk.meeting()
        for _ in 0..<5_000 where desk.files.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(desk.files.count == 2)
        await desk.exporter.stop()
    }
}

struct StorageMoverTests {
    private let desk: Desk
    init() throws { desk = try Desk() }

    private func capture(_ name: String, in folder: String = "Mac/Capturas") async throws -> CaptureItem {
        try desk.home.write(name, to: "\(folder)/\(name)")
        let item = CaptureItem(kind: .screenshot, fileURL: desk.home.url.appending(path: "\(folder)/\(name)"), pixelWidth: 1, pixelHeight: 1)
        try await CaptureStore(database: desk.database).save(item)
        return item
    }
    private func mover(_ mirror: NotesMirror? = nil) -> StorageMover {
        StorageMover(database: desk.database, exporter: desk.exporter, mirror: mirror) { [settings = desk.settings] in settings.withLock { $0 } }
    }
    private func paths() async throws -> [String] {
        try await CaptureStore(database: desk.database).captures(limit: 9).map { String($0.fileURL.path.dropFirst(desk.home.url.path.count + 1)) }.sorted()
    }

    @Test func takesWhatTheAppWrote() async throws {
        var meeting = try await desk.meeting()
        try await desk.image("a.png", at: 60, of: meeting)
        try await desk.exporter.sync()
        _ = try await capture("a.png")
        // From before there were subfolders.
        _ = try await capture("velha.png", in: "Mac")
        _ = try await capture("fora.png", in: "Outra")
        try desk.home.write("Contas", to: "Mac/Contas.txt")

        desk.use("\(Desk.drive)/Nocthly")
        #expect(try await mover().move(from: desk.mac, to: desk.cloud) == 5)
        #expect(desk.files.filter { !$0.hasPrefix(Desk.drive) } == ["Mac/Contas.txt", "Outra/fora.png"])
        #expect(desk.files.count { $0.hasPrefix("\(Desk.drive)/Nocthly/Reuniões/") } == 3)
        #expect(try await paths() == ["\(Desk.drive)/Nocthly/Capturas/a.png", "\(Desk.drive)/Nocthly/Capturas/velha.png", "Outra/fora.png"])
        #expect(!desk.home.exists("Mac/Reuniões") && !desk.home.exists("Mac/Capturas"))

        // The meeting goes on in its new place.
        meeting.summary = "Novo resumo"
        try await desk.meetings.save(meeting)
        try await desk.exporter.sync()
        #expect(desk.files.count { $0.contains("Reuniões/") } == 3)
        #expect(try desk.text("/Not").contains("Novo resumo"))
        #expect(try await mover().move(from: desk.mac, to: desk.cloud) == 0)
    }

    @Test func nothingIsReplacedThere() async throws {
        _ = try await capture("a.png")
        try desk.home.write("De outra pessoa", to: "\(Desk.drive)/Nocthly/Capturas/a.png")
        desk.use("\(Desk.drive)/Nocthly")
        #expect(try await mover().move(from: desk.mac, to: desk.cloud) == 1)
        #expect(try desk.home.read("\(Desk.drive)/Nocthly/Capturas/a.png") == "De outra pessoa")
        #expect(try await paths() == ["\(Desk.drive)/Nocthly/Capturas/a 2.png"])
    }

    @Test func aPlaceThatIsNotThereMovesNothing() async throws {
        _ = try await capture("a.png")
        try FileManager.default.removeItem(at: desk.home.url.appending(path: Desk.drive))
        await #expect(throws: FolderAccess.Problem.self) { try await mover().move(from: desk.mac, to: desk.cloud) }
        #expect(try await paths() == ["Mac/Capturas/a.png"])
        #expect(desk.files == ["Mac/Capturas/a.png"])
    }

    /// A drive that is off is not an empty folder, and its files are not forgotten.
    @Test func whatIsInAPlaceThatIsGoneIsStillKnown() async throws {
        desk.use("\(Desk.drive)/Nocthly")
        try await desk.meeting()
        try await desk.exporter.sync()
        _ = try await capture("a.png", in: "\(Desk.drive)/Nocthly/Capturas")
        let drive = desk.home.url.appending(path: Desk.drive), away = desk.home.url.appending(path: "Away")
        try FileManager.default.moveItem(at: drive, to: away)

        desk.use("Mac")
        await #expect(throws: StorageMoveError.self) { try await mover().move(from: desk.cloud, to: desk.mac) }
        #expect(try await paths() == ["\(Desk.drive)/Nocthly/Capturas/a.png"])
        #expect(!desk.files.contains { $0.hasPrefix("Mac/") })

        try FileManager.default.moveItem(at: away, to: drive)
        #expect(try await mover().move(from: desk.cloud, to: desk.mac) == 3)
        #expect(desk.files.count == 3 && desk.files.allSatisfy { $0.hasPrefix("Mac/") })
    }

    @Test func aFolderRenamedByThePersonGoesUnderItsName() async throws {
        var meeting = try await desk.meeting()
        try await desk.exporter.sync()
        let folder = (try #require(desk.file("/Not")) as NSString).deletingLastPathComponent
        try FileManager.default.moveItem(at: desk.home.url.appending(path: folder), to: desk.mac.appending(path: "Reuniões/Beta"))

        desk.use("\(Desk.drive)/Nocthly")
        #expect(try await mover().move(from: desk.mac, to: desk.cloud) == 2)
        meeting.title = "Outro nome"
        try await desk.meetings.save(meeting)
        try await desk.exporter.sync()
        #expect(desk.files.count == 2 && desk.files.allSatisfy { $0.hasPrefix("\(Desk.drive)/Nocthly/Reuniões/Beta/") })
    }

    @Test func aFolderDeletedByThePersonDoesNotComeBack() async throws {
        try await desk.meeting()
        try await desk.exporter.sync()
        try FileManager.default.removeItem(at: desk.home.url.appending(path: (try #require(desk.file("/Not")) as NSString).deletingLastPathComponent))
        desk.use("\(Desk.drive)/Nocthly")
        #expect(try await mover().move(from: desk.mac, to: desk.cloud) == 0)
        try await desk.exporter.sync()
        #expect(desk.files.isEmpty)
    }

    @Test func capturesWithTheirOwnFolderStay() async throws {
        _ = try await capture("a.png", in: "Mac/Minhas")
        desk.settings.withLock { [mac = desk.mac] in $0.capture.folder = mac.appending(path: "Minhas") }
        #expect(try await mover().move(from: desk.mac, to: desk.cloud) == 0)
        #expect(desk.files == ["Mac/Minhas/a.png"])
    }

    @Test func aFolderInsideTheOldOneWorksToo() async throws {
        _ = try await capture("a.png")
        let inside = desk.mac.appending(path: "Nocthly")
        #expect(try await mover().move(from: desk.mac, to: inside) == 1)
        #expect(desk.files.count == 1 && desk.files.allSatisfy { $0.hasPrefix("Mac/Nocthly/Capt") })
        #expect(try await mover().move(from: inside, to: desk.mac) == 1)
        #expect(desk.files.count == 1 && desk.files.allSatisfy { $0.hasPrefix("Mac/Capt") })
    }

    @Test func notesLeaveOnceTheNewFolderHasThem() async throws {
        desk.settings.withLock { $0.storage.keepsNotes = true }
        let notes = NoteStore(database: desk.database), mirror = NotesMirror(database: desk.database, folder: desk.mac.appending(path: "Notas"))
        try await notes.save(Note(body: "Compras"))
        try await notes.save(Note(body: "Ideias"))
        try await mirror.sync()
        try desk.home.write("De outra pessoa", to: "Mac/Notas/Lista.md")
        #expect(desk.files.count == 3)

        desk.use("\(Desk.drive)/Nocthly")
        #expect(try await mover(mirror).move(from: desk.mac, to: desk.cloud) == 2)
        #expect(desk.files == ["\(Desk.drive)/Nocthly/Notas/Compras.md", "\(Desk.drive)/Nocthly/Notas/Ideias.md", "Mac/Notas/Lista.md"])
        #expect(try await notes.notes().count == 2)
    }

    /// Tags, for example. They are not part of the note, so only the file has them.
    @Test func whatOtherAppsKeepInANoteGoesAlong() async throws {
        desk.settings.withLock { $0.storage.keepsNotes = true }
        let notes = NoteStore(database: desk.database), mirror = NotesMirror(database: desk.database, folder: desk.mac.appending(path: "Notas"))
        try await notes.save(Note(body: "Compras"))
        try await mirror.sync()
        let old = try desk.home.read("Mac/Notas/Compras.md")
        let tagged = old.replacing("---\nCompras", with: "tags: [casa]\n---\nCompras")
        #expect(tagged != old)
        try desk.home.write(tagged, to: "Mac/Notas/Compras.md")

        desk.use("\(Desk.drive)/Nocthly")
        #expect(try await mover(mirror).move(from: desk.mac, to: desk.cloud) == 1)
        #expect(try desk.home.read("\(Desk.drive)/Nocthly/Notas/Compras.md") == tagged)
        #expect(!desk.home.exists("Mac/Notas/Compras.md"))
        #expect(try await mirror.sync() == NotesMirror.Report())
    }

    @Test func theErrorSaysWhatStayed() {
        let error = StorageMoveError(moved: 3, stayed: 2, reason: "O disco está cheio.")
        #expect(error.localizedDescription.contains("3") && error.localizedDescription.contains("2") && error.localizedDescription.contains("cheio"))
        #expect(!StorageMoveError(moved: 1, stayed: 1).localizedDescription.contains(/arquivos|files|ficaram/))
    }
}
