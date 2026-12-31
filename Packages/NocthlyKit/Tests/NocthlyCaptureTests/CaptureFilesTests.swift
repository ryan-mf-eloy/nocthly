import CoreGraphics
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyCapture

struct CaptureFilesTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "NocthlyCaptureTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let date = Date(timeIntervalSince1970: 1_785_422_402)

    @Test func namesFollowTheLanguage() throws {
        let zone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        #expect(CaptureFiles.baseName(for: .screenshot, at: date, language: .portuguese, timeZone: zone) == "Captura 2026-07-30 às 11.40.02")
        #expect(CaptureFiles.baseName(for: .screenshot, at: date, language: .english, timeZone: zone) == "Screenshot 2026-07-30 at 11.40.02")
        #expect(CaptureFiles.baseName(for: .recording, at: date, language: .portuguese, timeZone: zone) == "Gravação 2026-07-30 às 11.40.02")
        #expect(CaptureFiles.baseName(for: .recording, at: date, language: .english, timeZone: zone) == "Recording 2026-07-30 at 11.40.02")
    }

    @Test func neverOverwrites() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = try CaptureFiles.write(Data([1]), named: "Captura", extension: "png", in: folder)
        let second = try CaptureFiles.write(Data([2]), named: "Captura", extension: "png", in: folder)
        #expect(first.lastPathComponent == "Captura.png")
        #expect(second.lastPathComponent == "Captura 2.png")
        #expect(try Data(contentsOf: first) == Data([1]))
        #expect(CaptureFiles.unusedURL(named: "Captura", extension: "png", in: folder).lastPathComponent == "Captura 3.png")
    }

    @Test func createsTheFolderAndSavesThere() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = CaptureFiles(defaultFolder: folder.appending(path: "Nocthly", directoryHint: .isDirectory))
        let image = CapturedImage(image: try Pixels.solid(width: 12, height: 8, .red), scale: 2)
        let item = try files.save(image, settings: AppSettings.Capture(), recognizedText: "Oi", createdAt: date)
        #expect(item.kind == .screenshot)
        #expect(item.pixelWidth == 12 && item.pixelHeight == 8)
        #expect(item.recognizedText == "Oi")
        #expect(item.fileURL.pathExtension == "png")
        #expect(item.fileURL.deletingLastPathComponent().lastPathComponent == "Nocthly")
        #expect(FileManager.default.fileExists(atPath: item.fileURL.path(percentEncoded: false)))
    }

    @Test func chosenFolderWins() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var settings = AppSettings.Capture()
        settings.folder = folder
        settings.imageFormat = .jpeg
        let item = try CaptureFiles(defaultFolder: URL(filePath: "/nonexistent")).save(
            CapturedImage(image: try Pixels.solid(width: 4, height: 4, .blue)), settings: settings
        )
        #expect(item.fileURL.pathExtension == "jpg")
        #expect(item.fileURL.path(percentEncoded: false).hasPrefix(folder.path(percentEncoded: false)))
    }

    @Test func aDriveThatIsGoneDoesNotCostTheCapture() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appending(path: "Library/CloudStorage/Dropbox"), withIntermediateDirectories: true)
        let drive = folder.appending(path: "Library/CloudStorage/Dropbox"), mac = folder.appending(path: "Pictures/Nocthly/Capturas")
        let notices = MutexBox(0), root = MutexBox(drive.appending(path: "Nocthly"))
        try FileManager.default.createDirectory(at: drive.appending(path: "Nocthly/Capturas"), withIntermediateDirectories: true)
        let files = CaptureFiles(root: { root.withLock { $0 } }, fallback: mac) { notices.withLock { $0 += 1 } }
        let image = CapturedImage(image: try Pixels.solid(width: 4, height: 4, .blue))
        func saved() throws -> String { try files.save(image, settings: AppSettings.Capture()).fileURL.path(percentEncoded: false) }

        #expect(try saved().contains("Dropbox/Nocthly/Capturas/"))
        #expect(notices.withLock { $0 } == 0)
        try FileManager.default.removeItem(at: drive)
        #expect(try saved().contains("Pictures/Nocthly/Capturas/"))
        #expect(notices.withLock { $0 } == 1)
        #expect(!FileManager.default.fileExists(atPath: drive.path(percentEncoded: false)))
        // The folder is read again each time.
        root.withLock { $0 = mac.deletingLastPathComponent() }
        #expect(try saved().contains("Pictures/Nocthly/Capturas/"))
        #expect(notices.withLock { $0 } == 1)
    }

    @Test func unusableFolderIsReported() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "file")
        try Data([1]).write(to: file)
        var settings = AppSettings.Capture()
        settings.folder = file.appending(path: "inside")
        #expect(throws: CaptureError.self) { try CaptureFiles().folder(for: settings) }
    }
}

struct CapturedImageTests {
    @Test(arguments: [AppSettings.Capture.ImageFormat.png, .jpeg])
    func roundTripKeepsSizeAndDensity(format: AppSettings.Capture.ImageFormat) throws {
        let image = CapturedImage(image: try Pixels.solid(width: 40, height: 20, .green), scale: 2)
        let copy = try CapturedImage(data: try image.data(as: format))
        #expect(copy.pixelSize == PixelSize(width: 40, height: 20))
        #expect(copy.scale == 2)
        #expect(try Pixels(copy.image).isClose(to: .green, x: 20, y: 10, tolerance: 12))
    }

    @Test func heicRoundTrip() throws {
        let image = CapturedImage(image: try Pixels.solid(width: 64, height: 64, .green), scale: 2)
        withKnownIssue("Some virtual machines have no HEIC encoder", isIntermittent: true) {
            let copy = try CapturedImage(data: try image.data(as: .heic))
            #expect(copy.pixelSize == PixelSize(width: 64, height: 64))
        }
    }

    @Test func transparencyBecomesWhiteInJPEG() throws {
        let clear = try Pixels.solid(width: 16, height: 16, AnnotationColor(red: 0, green: 0, blue: 0, alpha: 0))
        let copy = try CapturedImage(data: try CapturedImage(image: clear).data(as: .jpeg))
        #expect(try Pixels(copy.image).isClose(to: .white, x: 8, y: 8, tolerance: 6))
    }

    @Test func garbageIsNotAnImage() {
        #expect(throws: CaptureError.unreadableImage) { try CapturedImage(data: Data("no".utf8)) }
    }
}
