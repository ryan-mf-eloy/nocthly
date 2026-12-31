import Foundation
import NocthlyCore
import Testing
@testable import NocthlyFiles

struct ReaderTests {
    private let folder: TemporaryFolder
    private let reader = FileReader()

    init() throws { folder = try TemporaryFolder() }

    // MARK: What a file is

    @Test(arguments: [
        ("a.pdf", "%PDF-1.7", FileAttachment.Kind.document, "application/pdf"), ("a.txt", "%PDF-1.7", .document, "application/pdf"),
        ("a.rtf", "{\\rtf1 x}", .document, "application/rtf"), ("a.html", "<p>", .document, "text/html"), ("page", "<!DOCTYPE HTML>", .document, "text/html"),
        ("a.csv", "a;b", .sheet, "text/csv"), ("main.swift", "let a = 1", .text, "text/plain"), ("LICENSE", "MIT", .text, "text/plain"), ("a.md", "# A", .text, "text/markdown"),
        ("a.wav", "RIFF....WAVE", .audio, "audio/wav"), ("a.mp3", "ID3.", .audio, "audio/mpeg"), ("voice.opus", "OggS", .audio, "audio/opus"),
        ("a.m4a", "....ftypM4A ", .audio, "audio/m4a"), ("a.mp4", "....ftypisom", .video, "video/mp4"), ("a.mov", "....ftypqt  ", .video, "video/mov"),
        ("photo.jpg", "....ftypheic", .image, "image/heic"), ("a.webp", "RIFF....WEBP", .image, "image/webp"), ("a.gif", "GIF89a", .image, "image/gif"),
    ])
    func theFirstBytesDecide(_ name: String, _ head: String, _ kind: FileAttachment.Kind, _ mimeType: String) throws {
        let type = try FileType(name: name, head: Data(head.utf8))
        #expect(type.kind == kind)
        #expect(type.mimeType == mimeType)
    }

    /// Their first bytes are the ones of a recording by chance.
    @Test func aTextIsNotARecording() throws {
        let wide = Data([0xFF, 0xFE]) + (try #require("Ação".data(using: .utf16LittleEndian)))
        #expect(try FileType(name: "notas.txt", head: wide).kind == .text)
        #expect(try FileType(name: "a.txt", head: Data("The free plan has no limits".utf8)).kind == .text)
        #expect(try FileType(name: "a.txt", head: Data("The wide screen".utf8)).kind == .text)
        #expect(try FileType(name: "a.mov", head: Data([0, 0, 0, 8]) + Data("wide".utf8) + Data([0, 0, 1, 0]) + Data("mdat".utf8)).kind == .video)
        #expect(try FileType(name: "a.mp3", head: Data([0xFF, 0xFB, 0x90, 0])).mimeType == "audio/mpeg")
    }

    @Test(arguments: [
        ("a.zip", "PK\u{3}\u{4}", FileReadingError.unsupported), ("a.pages", "PK\u{3}\u{4}", .needsExport), ("a.key", "PK\u{3}\u{4}", .needsExport),
        ("a.pdf", "\u{0}\u{1}\u{2}", .unsupported),
    ])
    func saysWhyItCannot(_ name: String, _ head: String, _ error: FileReadingError) {
        #expect(throws: error) { try FileType(name: name, head: Data(head.utf8)) }
    }

    @Test func officeFilesWithAPasswordAreLocked() {
        let old = Data([0xD0, 0xCF, 0x11, 0xE0])
        #expect(throws: FileReadingError.locked) { try FileType(name: "a.xlsx", head: old) }
        #expect(throws: FileReadingError.needsExport) { try FileType(name: "a.xls", head: old) }
        #expect((try? FileType(name: "a.doc", head: old))?.format == .oldWord)
    }

    @Test func describesWithoutReading() async throws {
        let sheet = try folder.write(ZipBuilder([
            "xl/workbook.xml": "<workbook><sheets><sheet name=\"A\" r:id=\"r\"/><sheet name=\"B\" r:id=\"r\"/></sheets></workbook>",
            "xl/_rels/workbook.xml.rels": Office.links([("r", "worksheet", "worksheets/sheet1.xml")]),
        ]).data, as: "Orc\u{327}amento.xlsx")
        let file = try await reader.describe(sheet)
        #expect(file.name == "Orçamento.xlsx")
        #expect(file.kind == .sheet)
        #expect(file.pageCount == 2)
        #expect(file.byteCount > 100)
        let word = try folder.write(Office.word("", extra: ["docProps/app.xml": "<Properties><Pages>12</Pages></Properties>"]), as: "a.docx")
        #expect(try await reader.describe(word).pageCount == 12)
    }

    @Test func refusesFoldersEmptyFilesAndMissingOnes() async throws {
        await #expect(throws: FileReadingError.folder) { try await reader.describe(folder.url) }
        await #expect(throws: FileReadingError.missing) { try await reader.describe(folder.url.appending(path: "gone.txt")) }
        let empty = try folder.write("", as: "empty.txt")
        await #expect(throws: FileReadingError.empty) { try await reader.describe(empty) }
        let pages = folder.url.appending(path: "Old.pages")
        try FileManager.default.createDirectory(at: pages, withIntermediateDirectories: true)
        await #expect(throws: FileReadingError.needsExport) { try await reader.describe(pages) }
    }

    /// A harmless name must not hide what goes.
    @Test func aLinkIsShownAsWhatItLeadsTo() async throws {
        let secret = try folder.write("key", as: "secret.txt"), link = folder.url.appending(path: "photo.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: secret)
        #expect(try await reader.describe(link).name == "secret.txt")
    }

    @Test func aHugeFileIsRefusedBeforeItIsRead() async throws {
        let file = try folder.write("a", as: "huge.txt")
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(ReadingLimits.document) + 1)
        try handle.close()
        await #expect(throws: FileReadingError.unsupported) { try await reader.describe(file) }
        let text = try folder.write(String(repeating: "a", count: 5000), as: "huge2.txt")
        let end = try FileHandle(forWritingTo: text)
        try end.truncate(atOffset: UInt64(ReadingLimits.document) + 1)
        try end.close()
        await #expect(throws: FileReadingError.tooLarge(limit: ReadingLimits.document)) { try await reader.describe(text) }
    }

    // MARK: Contents

    @Test func longTextsAreCutAndSaidToBe() async throws {
        let long = try folder.write(String(repeating: "linha\r\n", count: 500_000), as: "a.log")
        let content = try await reader.read(long)
        #expect(content.isPartial)
        #expect(content.text.utf8.count <= ReadingLimits.characters)
        #expect(!content.text.contains("\r"))
        let short = try await reader.read(folder.write("a;b\n1;2\n", as: "a.csv"))
        #expect(short == FileContent(text: "a;b\n1;2"))
    }

    @Test func nothingToReadIsAnError() async throws {
        let blank = try folder.write(Office.word("<w:p/>"), as: "a.docx")
        await #expect(throws: FileReadingError.empty) { try await reader.read(blank) }
    }

    @Test func whoWantsTheSameFileWaitsForOneReading() async throws {
        let speech = Speech(), recording = try folder.write("ID3.....", as: "call.mp3")
        let reader = FileReader(speech: speech)
        async let first = reader.read(recording), second = reader.read(recording)
        let gone = Task { try await reader.read(recording) }
        gone.cancel()
        await #expect(throws: CancellationError.self) { try await gone.value }
        speech.open()
        #expect(try await first == second)
        #expect(try await first.text == "[0:00] Hello\n[1:05] World")
        #expect(speech.calls == 1)
    }

    @Test func givingUpEndsTheReading() async throws {
        let speech = Speech(), recording = try folder.write("ID3.....", as: "call.mp3")
        let reader = FileReader(speech: speech)
        let only = Task { try await reader.read(recording) }
        await speech.begun()
        only.cancel()
        await #expect(throws: CancellationError.self) { try await only.value }
        await speech.ended()
    }

    // MARK: Recordings

    /// Whoever gives up while it waits must not let the next one in before its turn.
    @Test func recordingsAreHeardOneAtATime() async throws {
        let speech = Speech(), reader = FileReader(speech: speech)
        let files = try (0..<3).map { try folder.write("ID3.....", as: "\($0).mp3") }
        let first = Task { try await reader.read(files[0]) }
        await speech.begun()
        let second = Task { try await reader.read(files[1]) }
        second.cancel()
        _ = await second.result
        let third = Task { try await reader.read(files[2]) }
        for _ in 0..<200 { await Task.yield() }
        #expect(speech.calls == 1)
        speech.open()
        #expect(try await first.value == third.value)
        #expect(speech.calls == 2)
    }

    @Test func whatWasHeardSurvivesAFailure() throws {
        let frame = RecordingReader.Frame(time: 62, image: ImageAttachment(data: Data([1]), mimeType: "image/jpeg"))
        let lines = [SpokenLine(start: 3, text: " Bom dia "), SpokenLine(start: 3700, text: "Fim"), SpokenLine(start: 9, text: " ")]
        let video = try RecordingReader.content(lines: lines, frames: [frame], isCut: false, failure: FileReadingError.tooSlow)
        #expect(video.text == "## Frames\n\n[image 1] at 1:02\n\n## What is said\n\n[0:03] Bom dia\n[1:01:40] Fim")
        #expect(video.images == [frame.image])
        #expect(video.isPartial)
        #expect(throws: FileReadingError.tooSlow) { try RecordingReader.content(lines: [], frames: [], isCut: false, failure: FileReadingError.tooSlow) }
        // An audio where nobody speaks.
        #expect(throws: FileReadingError.empty) { try RecordingReader.content(lines: [], frames: [], isCut: false, failure: nil) }
        #expect(try !RecordingReader.content(lines: [], frames: [frame], isCut: false, failure: nil).isPartial)
    }

    @Test func onlyAFailureThatMayPassIsWorthAnotherTry() throws {
        let frame = RecordingReader.Frame(time: 0, image: ImageAttachment(data: Data([1]), mimeType: "image/jpeg"))
        func content(_ failure: (any Error)?) throws -> FileContent {
            try RecordingReader.content(lines: [], frames: [frame], isCut: false, failure: failure)
        }
        // A video without sound has all that there is.
        let silent = try content(FileReadingError.empty)
        #expect(!silent.isPartial && !silent.mayGetBetter)
        let slow = try content(FileReadingError.tooSlow)
        #expect(slow.isPartial && !slow.mayGetBetter)
        let offline = try content(URLError(.notConnectedToInternet))
        #expect(offline.isPartial && offline.mayGetBetter)
        // A file that breaks off is as it is, and an hour that was heard is not heard again for each question.
        #expect(try !content(FileReadingError.damaged).mayGetBetter)
        let heard = try RecordingReader.content(lines: [SpokenLine(start: 0, text: "oi")], frames: [], isCut: false, failure: URLError(.timedOut))
        #expect(heard.isPartial && !heard.mayGetBetter)
    }

    // MARK: Time

    @Test func workThatNeverComesBackIsLeftBehind() async {
        let held = MutexBox<CheckedContinuation<Void, Never>?>(nil)
        await #expect(throws: FileReadingError.tooSlow) {
            try await Pace.within(.milliseconds(20)) { await withCheckedContinuation { continuation in held.withLock { $0 = continuation } } }
        }
        // Only now, long after anybody waits for it.
        while held.withLock({ $0 }) == nil { await Task.yield() }
        held.withLock { $0?.resume() }
    }

    @Test func aSlowFileEndsWithThePace() throws {
        let pace = Pace(.zero)
        #expect(throws: FileReadingError.tooSlow) { try WebPage.text(String(repeating: "<b>a</b>", count: 5000), pace: pace) }
        var xml = try XMLReader(Array(String(repeating: "<b/>", count: 5000).utf8), pace: pace)
        #expect(throws: FileReadingError.tooSlow) { while try xml.next() != nil {} }
    }
}

/// Speaks when the test lets it.
private final class Speech: SpeechReading {
    private struct State { var calls = 0, isOpen = false, hasEnded = false }
    private let state = MutexBox(State())

    var calls: Int { state.withLock { $0.calls } }
    func open() { state.withLock { $0.isOpen = true } }
    func begun() async { await wait { $0.calls > 0 } }
    func ended() async { await wait { $0.hasEnded } }

    private func wait(_ condition: @Sendable (State) -> Bool) async {
        while !state.withLock({ condition($0) }) { await Task.yield() }
    }

    func listen(to recording: URL, upTo limit: TimeInterval, onLine: @escaping @Sendable (SpokenLine) -> Void) async throws {
        state.withLock { $0.calls += 1 }
        defer { state.withLock { $0.hasEnded = true } }
        while !state.withLock({ $0.isOpen }) { try await Task.sleep(for: .milliseconds(2)) }
        onLine(SpokenLine(start: 0, text: "Hello"))
        onLine(SpokenLine(start: 65, text: "World"))
    }
}
