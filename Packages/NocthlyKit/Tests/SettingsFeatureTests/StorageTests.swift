import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import SettingsFeature

@MainActor
@Suite("Where to save")
struct StorageTests {
    private struct Failed: LocalizedError { var errorDescription: String? { "disk full" } }

    private func place(_ id: String, in model: SettingsModel) throws -> StorageLocation {
        try #require(model.storage.places.first { $0.id == id })
    }

    @Test func thisMacIsTheUsualPlace() async throws {
        let model = makeModel()
        #expect(model.storage.chosen == nil)
        await model.storage.check()
        #expect(model.storage.chosen?.id == StorageLocation.macID)
        #expect(model.storage.isAvailable == true && model.storage.problem == nil)
    }

    /// Knowing where the files go must not write in the drive, which can make macOS ask the person.
    @Test func onlyTheChosenFolderIsTriedAndOnlyOnce() async {
        let storage = CountingStorage()
        let model = makeModel { $0.storage = storage }
        await model.storage.load()
        #expect(storage.tried.withLock { $0 }.isEmpty && !model.storage.places.isEmpty)
        await model.storage.check()
        #expect(storage.tried.withLock { $0 } == [model.storage.folder])
    }

    @Test func aFolderThatIsGoneIsNotCalledThisMac() async {
        let model = makeModel { $0.storage = CountingStorage(isAvailable: false) }
        model.storage.use(URL(filePath: "/Volumes/Disk/Nocthly"))
        await model.storage.check()
        inLanguage(.english) {
            #expect(model.storage.problem == "The folder is not available")
        }
    }

    @Test func everyDriveThatGetsFilesIsNamed() async throws {
        let model = makeModel()
        await model.storage.load()
        #expect(model.storage.drivesInUse.isEmpty)
        // Only the captures, in a folder of their own.
        model.settings.settings.capture.folder = try place("dropbox", in: model).folder
        #expect(model.storage.drivesInUse == ["Dropbox"])
        model.storage.use(try place("google-drive", in: model).folder)
        #expect(model.storage.drivesInUse == ["Google Drive", "Dropbox"])
        // Nothing else goes to the general folder.
        model.settings.settings.storage.keepsMeetings = false
        model.settings.settings.storage.keepsNotes = false
        #expect(model.storage.drivesInUse == ["Dropbox"])
    }

    @Test func oneClickChoosesADriveAndThisMacGoesBack() async throws {
        let model = makeModel()
        await model.storage.load()
        let drive = try place("google-drive", in: model)
        model.choose(drive)
        #expect(model.settings.settings.storage.folder == drive.folder)
        #expect(model.storage.chosen == drive)
        model.choose(try place("mac", in: model))
        #expect(model.settings.settings.storage.folder == nil)
    }

    @Test func aFolderInsideADriveBelongsToIt() async throws {
        let model = makeModel()
        await model.storage.load()
        let root = try #require(try place("google-drive", in: model).root)
        model.storage.use(root.appending(path: "Trabalho/Nocthly"))
        #expect(model.storage.chosen?.id == "google-drive")
        // The same start of a name is not the same folder.
        model.storage.use(URL(filePath: root.path + " antigo/Nocthly"))
        #expect(model.storage.chosen?.id == "mac")
        // Choosing the place it is already in keeps the folder.
        model.storage.use(root.appending(path: "Trabalho"))
        model.choose(try place("google-drive", in: model))
        #expect(model.storage.folder.lastPathComponent == "Trabalho")
    }

    @Test func aDriveThatIsNotHereLeadsToItsPage() async throws {
        let system = FakeSystem()
        let model = makeModel { $0.system = system }
        await model.storage.load()
        let box = try place("box", in: model)
        model.choose(box)
        #expect(system.opened == [box.website])
        #expect(model.settings.settings.storage.folder == nil)
    }

    @Test func saysWhenTheDriveIsOffline() async throws {
        let model = makeModel()
        await model.storage.load()
        model.choose(try place("dropbox", in: model))
        #expect(model.storage.isAvailable == nil)
        await model.storage.check()
        #expect(model.storage.problem?.contains("Dropbox") == true)
    }

    @Test func offersToBringTheFilesOnlyWhenItCan() async throws {
        let old = AppSettings.standardStorageFolder, new = URL(filePath: "/tmp/new")
        let without = makeModel()
        without.storage.use(new)
        #expect(without.storage.offer == nil)

        let moved = MutexBox<[URL]>([])
        let model = makeModel(moving: { from, to in
            moved.withLock { $0 = [from, to] }
            return 12
        })
        model.storage.use(new)
        #expect(model.storage.offer?.from == old && model.storage.offer?.to == new)
        #expect(await model.storage.move() == 12)
        #expect(moved.withLock { $0 } == [old, new])
        #expect(model.storage.offer == nil)
    }

    @Test func aFolderOnThisMacCanBeLeft() async {
        let model = makeModel()
        await model.storage.load()
        #expect(!model.storage.isOwnFolderHere)
        model.storage.use(URL(filePath: "/tmp/mine"))
        #expect(model.storage.isOwnFolderHere)
        model.storage.use(nil)
        #expect(!model.storage.isOwnFolderHere)
    }

    @Test func goingBackLeavesNothingToBring() {
        let model = makeModel(moving: { _, _ in 0 })
        model.storage.use(URL(filePath: "/tmp/new"))
        model.storage.use(nil)
        #expect(model.storage.offer == nil)
        model.storage.use(URL(filePath: "/tmp/new"))
        model.storage.dismissOffer()
        #expect(model.storage.offer == nil)
    }

    /// Nothing went yet, so the files are still where they were at first.
    @Test func changingTwiceBringsFromTheFirstFolder() {
        let model = makeModel(moving: { _, _ in 0 })
        model.storage.use(URL(filePath: "/tmp/one"))
        model.storage.use(URL(filePath: "/tmp/two"))
        #expect(model.storage.offer?.from == AppSettings.standardStorageFolder)
        #expect(model.storage.offer?.to == URL(filePath: "/tmp/two"))
    }

    /// Something may have been saved in the one in the middle.
    @Test func whatWasSavedInBetweenComesToo() async {
        let one = URL(filePath: "/tmp/one"), two = URL(filePath: "/tmp/two"), moved = MutexBox<[[URL]]>([])
        let model = makeModel(moving: { from, to in
            moved.withLock { $0.append([from, to]) }
            return 2
        })
        for folder in [one, two, one, two] { model.storage.use(folder) }
        #expect(await model.storage.move() == 4)
        #expect(moved.withLock { $0 } == [[AppSettings.standardStorageFolder, two], [one, two]])
        #expect(model.storage.offer == nil)
    }

    @Test func aMoveThatEndsLeavesTheNextOfferAlone() async {
        let model = makeModel(moving: { _, _ in
            try await Task.sleep(for: .milliseconds(40))
            return 3
        })
        let one = URL(filePath: "/tmp/one"), two = URL(filePath: "/tmp/two")
        model.storage.use(one)
        async let count = model.storage.move()
        await settle { model.storage.offer?.isMoving == true }
        model.storage.use(two)
        #expect(await count == 3)
        #expect(model.storage.offer?.from == one && model.storage.offer?.to == two)
    }

    @Test func aMoveThatFailsCanBeTriedAgain() async {
        let model = makeModel(moving: { _, _ in throw Failed() })
        model.storage.use(URL(filePath: "/tmp/new"))
        #expect(await model.storage.move() == nil)
        #expect(model.storage.offer?.problem == "disk full")
        #expect(model.storage.offer?.isMoving == false)
    }

    @Test func capturesOutsideTheGeneralFolderNeedOneOfTheirOwn() async {
        let system = FakeSystem()
        let model = makeModel { $0.system = system }
        // Without a folder nothing changes.
        model.capturesInGeneralFolder = false
        await settle { !model.notch.isPinned }
        #expect(model.capturesInGeneralFolder)
        system.folder = URL(filePath: "/tmp/prints")
        model.capturesInGeneralFolder = false
        await settle { !model.capturesInGeneralFolder }
        #expect(model.settings.settings.capture.folder == system.folder)
        model.capturesInGeneralFolder = true
        #expect(model.settings.settings.capture.folder == nil)
    }

    @Test func forgettingTheNotesFolderCanBeUndone() {
        let model = makeModel()
        let folder = URL(filePath: "/tmp/vault")
        model.settings.settings.notes.mirrorFolder = folder
        model.forgetNotesFolder()
        #expect(model.settings.settings.notes.mirrorFolder == nil)
        #expect(model.toast != nil)
    }
}

private final class CountingStorage: StorageLocating {
    let tried = MutexBox<[URL]>([])
    let isAvailable: Bool
    init(isAvailable: Bool = true) { self.isAvailable = isAvailable }

    func locations() -> [StorageLocation] { [StorageLocation(id: StorageLocation.macID, name: "This Mac", root: URL(filePath: "/tmp"))] }
    func isAvailable(_ folder: URL) -> Bool {
        tried.withLock { $0.append(folder) }
        return isAvailable
    }
}

@Suite("Folder text")
struct FolderTextTests {
    private let home = URL(filePath: "/Users/bia/")

    @Test func foldersReadLikeInFinder() {
        #expect(FolderText.path(URL(filePath: "/Users/bia/Notes/"), home: home) == "~/Notes")
        #expect(FolderText.path(URL(filePath: "/Users/bia"), home: home) == "~")
        #expect(FolderText.path(URL(filePath: "/Users/biaggi/Notes"), home: home) == "/Users/biaggi/Notes")
        #expect(FolderText.path(URL(filePath: "/Volumes/Disk"), home: home) == "/Volumes/Disk")
    }

    @Test func thePathStartsAtTheDriveOrAtTheHomeFolder() {
        let root = URL(filePath: "/Users/bia/Library/CloudStorage/GoogleDrive-bia/My Drive")
        #expect(FolderText.crumbs(root.appending(path: "Work/Nocthly"), from: root, home: home) == ["My Drive", "Work", "Nocthly"])
        #expect(FolderText.crumbs(URL(filePath: "/Users/bia/Pictures/Nocthly"), from: nil, home: home) == ["Pictures", "Nocthly"])
        // Outside the drive it says it is in.
        #expect(FolderText.crumbs(URL(filePath: "/Users/bia/Pictures"), from: root, home: home) == ["Pictures"])
        #expect(FolderText.crumbs(URL(filePath: "/Volumes/Disk/Work"), from: nil, home: home) == ["Volumes", "Disk", "Work"])
    }
}
