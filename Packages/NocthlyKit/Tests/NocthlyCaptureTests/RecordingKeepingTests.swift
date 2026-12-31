import CoreMedia
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyCapture

struct FramePaceTests {
    private func time(_ tenths: Int64) -> CMTime { CMTime(value: tenths, timescale: 10) }

    @Test func framesOnlyGoForward() {
        var pace = FramePace()
        let taken = [10, 10, 9, 11].map { pace.takes(time($0)) }
        #expect(taken == [true, false, false, true])
    }

    @Test func aStillScreenIsWrittenAgain() {
        var pace = FramePace()
        let early = pace.repeats(at: time(100))
        #expect(early == nil, "nothing to repeat yet")
        _ = pace.takes(time(0))
        let repeated = [14, 15, 16].map { pace.repeats(at: time($0)) }
        #expect(repeated == [nil, time(10), nil])
        let follows = pace.takes(time(14))
        #expect(follows, "a frame that comes a little after the sound of the same moment still fits")
    }
}

struct RecordingShelfTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "NocthlyShelf-\(UUID().uuidString)", directoryHint: .isDirectory)

    @Test func whatIsBeingRecordedIsNotAbandoned() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = RecordingShelf(folder: folder)
        #expect(shelf.abandoned().isEmpty)
        var slot: RecordingShelf.Slot? = try shelf.add()
        let movie = try #require(slot).movie
        try Data("movie".utf8).write(to: movie)
        #expect(shelf.abandoned().isEmpty)
        // The app went down: the system takes its locks away.
        slot = nil
        let left = shelf.abandoned()
        #expect(left.map { $0.slot.movie.standardizedFileURL.path } == [movie.standardizedFileURL.path])
        #expect(shelf.abandoned().isEmpty, "somebody has it now")
    }

    @Test func aRecordingWithoutABeginningLeavesNothing() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = RecordingShelf(folder: folder)
        _ = try shelf.add()
        #expect(shelf.abandoned().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}

struct RecordingKeeperTests {
    private let base = FileManager.default.temporaryDirectory.appending(path: "NocthlyKeeper-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var mac: URL { base.appending(path: "mac", directoryHint: .isDirectory) }
    private var drive: URL { base.appending(path: "drive", directoryHint: .isDirectory) }
    private var shelf: RecordingShelf { RecordingShelf(folder: base.appending(path: "shelf", directoryHint: .isDirectory)) }
    private let date = Date(timeIntervalSince1970: 1_000)

    private func slot() throws -> RecordingShelf.Slot {
        try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
        let slot = try shelf.add()
        try Data("the movie".utf8).write(to: slot.movie)
        return slot
    }

    private func keeper(_ files: CaptureFiles, haste: Promise<Void> = Promise(), polishes: Bool = true) -> RecordingKeeper {
        RecordingKeeper(
            files: files, haste: haste,
            polish: { movie, folder in
                let output = folder.appending(path: "ready.mp4")
                return polishes && (try? FileManager.default.copyItem(at: movie, to: output)) != nil ? output : nil
            },
            examine: { _ in VideoFile(size: PixelSize(width: 320, height: 240), duration: 3) }
        )
    }

    private func names(_ folder: URL) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }

    @Test func theVideoGoesToItsFolderAndTheMovieGoesAway() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let slot = try slot(), drive = drive
        let item = try await keeper(CaptureFiles(root: { drive }, fallback: mac)).keep(slot, startedAt: date, settings: .init())
        #expect(item.fileURL.pathExtension == "mp4")
        #expect(item.fileURL.path.hasPrefix(drive.path))
        #expect(item.createdAt == date && item.duration == 3 && item.pixelWidth == 320)
        #expect(try Data(contentsOf: item.fileURL) == Data("the movie".utf8))
        #expect(names(item.fileURL.deletingLastPathComponent()) == [item.fileURL.lastPathComponent], "no half files")
        #expect(!FileManager.default.fileExists(atPath: slot.folder.path))
    }

    @Test func aDriveLostDuringTheRecordingCostsNothing() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let slot = try slot(), drive = drive, told = MutexBox(0)
        try FileManager.default.removeItem(at: drive)
        try Data().write(to: drive)
        let files = CaptureFiles(root: { drive }, fallback: mac) { told.withLock { $0 += 1 } }
        let item = try await keeper(files).keep(slot, startedAt: date, settings: .init())
        #expect(item.fileURL.path.hasPrefix(mac.path))
        #expect(told.withLock { $0 } == 1)
    }

    @Test func itsOwnFolderGivesWayToTheGeneralOne() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let slot = try slot(), drive = drive
        var settings = AppSettings.Capture()
        settings.folder = URL(filePath: "/Volumes/gone/captures")
        let item = try await keeper(CaptureFiles(root: { drive }, fallback: mac)).keep(slot, startedAt: date, settings: settings)
        #expect(item.fileURL.path.hasPrefix(drive.path))
    }

    @Test func whatNothingTakesWaitsForTheNextTime() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let slot = try slot()
        try Data().write(to: mac)
        await #expect(throws: CaptureError.self) {
            try await keeper(CaptureFiles(defaultFolder: mac)).keep(slot, startedAt: date, settings: .init())
        }
        #expect(FileManager.default.fileExists(atPath: slot.movie.path))
    }

    @Test func withoutTimeOrWithoutAnMP4TheMovieItselfIsKept() async throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let hurried = Promise<Void>()
        hurried.fulfill(())
        let files = CaptureFiles(defaultFolder: mac)
        let first = try await keeper(files, haste: hurried).keep(slot(), startedAt: date, settings: .init())
        let second = try await keeper(files, polishes: false).keep(slot(), startedAt: date, settings: .init())
        #expect(first.fileURL.pathExtension == "mov" && second.fileURL.pathExtension == "mov")
        #expect(first.fileURL != second.fileURL)
    }
}
