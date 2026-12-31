import Foundation
import Testing
@testable import NocthlyCore

/// A home folder made of names, which disappears with the test.
private final class Home: Sendable {
    let url = FileManager.default.temporaryDirectory.appending(path: "nocthly-home-\(UUID().uuidString)", directoryHint: .isDirectory)

    init(_ folders: String...) throws {
        for folder in ["Pictures"] + folders {
            try FileManager.default.createDirectory(at: url.appending(path: folder), withIntermediateDirectories: true)
        }
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    func path(_ location: StorageLocation?) -> String? {
        location?.root.map { String($0.path.dropFirst(url.path.count + 1)) }
    }
    func locations(_ languages: [String] = ["pt-BR"], chosen: String? = nil) -> [StorageLocation] {
        CloudDrives(home: url, languages: languages).locations(mac: url.appending(path: "Pictures"), chosen: chosen.map { url.appending(path: $0) })
    }
}

struct CloudDrivesTests {
    private let cloud = "Library/CloudStorage"

    @Test func aMacWithoutDrivesOffersThem() throws {
        let places = try Home().locations()
        #expect(places.map(\.id) == ["mac", "icloud", "google-drive", "dropbox", "onedrive", "box"])
        #expect(places.map(\.isInstalled) == [true, false, false, false, false, false])
        #expect(places.dropFirst().allSatisfy { $0.website?.scheme == "https" && $0.folder == nil })
    }

    @Test func drivesThatAreHereComeFirst() throws {
        let home = try Home("\(cloud)/Box-Box", "\(cloud)/GoogleDrive-ana@example.com", "Library/Mobile Documents/com~apple~CloudDocs", "\(cloud)/Boxer")
        let places = home.locations()
        #expect(places.map(\.id) == ["mac", "icloud", "google-drive", "box", "dropbox", "onedrive"])
        #expect(places.allSatisfy { $0.account == nil })
        #expect(home.path(places[1]) == "Library/Mobile Documents/com~apple~CloudDocs")
        #expect(home.path(places[2]) == "\(cloud)/GoogleDrive-ana@example.com/Meu Drive")
        #expect(home.path(places[3]) == "\(cloud)/Box-Box")
        #expect(places[3].folder?.lastPathComponent == "Nocthly")
    }

    @Test func eachAccountIsAPlace() throws {
        let home = try Home(
            "\(cloud)/GoogleDrive-ana@gmail.com", "\(cloud)/GoogleDrive-ana@acme.com", "\(cloud)/OneDrive-Personal", "\(cloud)/OneDrive-Acme",
            "\(cloud)/OneDrive-SharedLibraries-Acme", "\(cloud)/Dropbox"
        )
        let places = home.locations(["en-US"])
        #expect(places.filter { $0.service == "google-drive" }.map(\.account) == ["acme", "ana"])
        #expect(places.filter { $0.service == "onedrive" }.map(\.account).first == "Acme")
        #expect(places.filter { $0.service == "onedrive" }.count == 2)
        #expect(places.filter { $0.service == "dropbox" }.map(\.id) == ["dropbox"])
        #expect(Set(places.map(\.id)).count == places.count)
    }

    @Test func accountsThatLookAlikeKeepTheirWholeName() {
        #expect(CloudDrives.labels(["ana@acme.com", "bia@acme.com", "bia@gmail.com"]) == ["ana@acme.com", "bia@acme.com", "bia"])
    }

    @Test func anOldFolderOnlyCountsWithoutTheNewOne() throws {
        let old = try Home("Dropbox", "Google Drive")
        #expect(old.path(old.locations().first { $0.id == "dropbox" }) == "Dropbox")
        #expect(old.path(old.locations().first { $0.id == "google-drive" }) == "Google Drive")
        let both = try Home("Dropbox", "\(cloud)/Dropbox")
        #expect(both.path(both.locations().first { $0.id == "dropbox" }) == "\(cloud)/Dropbox")
    }

    @Test func theFolderOfGoogleFollowsTheSystemAndThenTheChoice() throws {
        let home = try Home("\(cloud)/GoogleDrive-ana@example.com")
        func root(_ languages: [String], _ chosen: String? = nil) -> String? {
            home.locations(languages, chosen: chosen).first { $0.service == "google-drive" }?.root?.lastPathComponent
        }
        #expect(root(["pt-BR", "en"]) == "Meu Drive")
        #expect(root(["pt-PT"]) == "O meu disco")
        #expect(root(["ja-JP", "en-US"]) == "My Drive")
        #expect(root(["pt-BR"], "\(cloud)/GoogleDrive-ana@example.com/My Drive/Nocthly") == "My Drive")
        #expect(root(["pt-BR"], "Pictures/Nocthly") == "Meu Drive")
    }

    @Test func aWrongGuessIsPutRightOnceChosen() throws {
        let google = "\(cloud)/GoogleDrive-ana@example.com"
        let home = try Home("\(google)/Shared drives", "\(google)/My Drive", "\(cloud)/Dropbox")
        let drives = CloudDrives(home: home.url, languages: ["pt-BR"])
        func settled(_ path: String, takesFiles: (URL) -> Bool = { _ in false }) -> String {
            String(drives.settled(home.url.appending(path: path), takesFiles: takesFiles).path.dropFirst(home.url.path.count + 1))
        }
        #expect(settled("\(google)/Meu Drive/Nocthly") == "\(google)/My Drive/Nocthly")
        #expect(settled("\(google)/My Drive/Nocthly") == "\(google)/My Drive/Nocthly")
        #expect(settled("\(cloud)/Dropbox/Nocthly") == "\(cloud)/Dropbox/Nocthly")
        #expect(settled("Pictures/Nocthly") == "Pictures/Nocthly")

        let other = "\(cloud)/GoogleDrive-bia@example.com"
        try FileManager.default.createDirectory(at: home.url.appending(path: "\(other)/Min enhet"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home.url.appending(path: "\(other)/Delade enheter"), withIntermediateDirectories: true)
        #expect(settled("\(other)/My Drive/Nocthly") { $0.lastPathComponent == "Min enhet" } == "\(other)/Min enhet/Nocthly")
        #expect(settled("\(other)/My Drive/Nocthly") == "\(other)/My Drive/Nocthly")
    }
}

struct FolderAccessTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "nocthly-access-\(UUID().uuidString)", directoryHint: .isDirectory)

    private func make(_ path: String) throws { try FileManager.default.createDirectory(at: root.appending(path: path), withIntermediateDirectories: true) }

    @Test func aDriveThatIsGoneIsNotMadeUp() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try make("Library/CloudStorage/Dropbox")
        let inside = root.appending(path: "Library/CloudStorage/Dropbox/Nocthly/Reuniões"), gone = root.appending(path: "Library/CloudStorage/Box-Box/Nocthly")
        try FolderAccess.probe(inside)
        #expect(!FolderAccess.isFolder(inside))
        try FolderAccess.prepare(inside)
        #expect(FolderAccess.isFolder(inside))
        #expect(throws: FolderAccess.Problem.self) { try FolderAccess.prepare(gone) }
        #expect(throws: FolderAccess.Problem.self) { try FolderAccess.probe(gone) }
        #expect(!FolderAccess.isFolder(root.appending(path: "Library/CloudStorage/Box-Box")))
        #expect(FolderAccess.nearestExisting(to: gone).lastPathComponent == "CloudStorage")
        #expect(try FileManager.default.contentsOfDirectory(atPath: inside.path).isEmpty)
    }

    @Test func aPathThatLostItsStartIsMissing() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try make("home")
        #expect(throws: FolderAccess.Problem.self) { try FolderAccess.prepare(root.appending(path: "home/Dropbox/Nocthly/Reuniões")) }
        try Data().write(to: root.appending(path: "home/file"))
        #expect(throws: FolderAccess.Problem.self) { try FolderAccess.prepare(root.appending(path: "home/file/Nocthly")) }
    }

    /// Every thread of the pool waiting at once: the work they wait for still has to run.
    @Test func manyWaitingAtOnceAreAllAnswered() async throws {
        let answers = await withTaskGroup(of: Int?.self) { group in
            for number in 0..<32 {
                group.addTask { try? FolderAccess.wait(in: URL(filePath: "/tmp/nocthly-\(number)")) { number } }
            }
            return await group.reduce(into: Set<Int>()) { if let number = $1 { $0.insert(number) } }
        }
        #expect(answers.count == 32)
    }

    @Test func aStuckDriveIsNotWaitedFor() async throws {
        let gate = DispatchSemaphore(value: 0), attempts = MutexBox(0)
        await #expect(throws: FolderAccess.Problem.self) {
            try await FolderAccess.run(in: root, within: .milliseconds(30)) { gate.wait() }
        }
        // Until it answers nobody else gets stuck there.
        await #expect(throws: FolderAccess.Problem.self) {
            try await FolderAccess.run(in: root, within: .seconds(20)) { attempts.withLock { $0 += 1 } }
        }
        #expect(attempts.withLock { $0 } == 0)
        #expect(try await FolderAccess.run(in: root.appending(path: "other")) { 7 } == 7)
        gate.signal()
        for _ in 0..<5_000 {
            if (try? await FolderAccess.run(in: root, { attempts.withLock { $0 += 1 } })) != nil { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(attempts.withLock { $0 } == 1)
        #expect(try FolderAccess.wait(in: root) { "done" } == "done")
    }
}
