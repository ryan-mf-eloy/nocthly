import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMedia

/// When the fixtures begin.
let start = Date(timeIntervalSince1970: 1_757_541_451)

func fixture(_ name: String) throws -> [Data] {
    let url = try #require(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "jsonl"))
    return try Data(contentsOf: url).split(separator: 0x0A).map { Data($0) }
}

func line(_ payload: String, diff: Bool = false) -> Data { Data(#"{"type":"data","diff":\#(diff),"payload":\#(payload)}"#.utf8) }

/// The first bytes of a picture of this size, which is all that is read of it here.
func picture(_ width: UInt8, _ height: UInt8) -> Data {
    Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, width, 0, 0, 0, height])
}

func song(
    _ title: String = "Night Drive", by artist: String = "The Paper Moons", in app: String = "com.apple.Music", at elapsed: TimeInterval = 0,
    measured: Date = start, of duration: TimeInterval? = 200, isPlaying: Bool = true, artwork: Data? = nil,
    commands: Set<MediaCommand.Kind> = [.toggle, .play, .pause, .next, .previous, .seek, .skip, .shuffle, .repeats]
) -> NowPlaying {
    NowPlaying(
        title: title, artist: artist, album: "", app: app, name: "Music", kind: .music, artwork: artwork, duration: duration,
        timeline: Timeline(elapsed: elapsed, measuredAt: measured, isPlaying: isPlaying), isShuffled: false, repeatMode: .off, commands: commands
    )
}

/// Waits for something that happens on another task, and gives up after a while that is long even for a busy machine.
func eventually(_ what: Comment? = nil, _ condition: @Sendable () async -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
    for _ in 0..<1_000 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    Issue.record(what ?? "It did not happen", sourceLocation: sourceLocation)
}

/// A program for the tests: a script for the shell, in its own folder.
struct TestProgram {
    let folder: URL
    let script: URL

    init(_ text: String) throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "nocthly-media-\(UUID().uuidString)", directoryHint: .isDirectory)
        script = folder.appending(path: "program.sh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try text.write(to: script, atomically: true, encoding: .utf8)
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
    func read(_ file: String) -> String { (try? String(contentsOf: folder.appending(path: file), encoding: .utf8)) ?? "" }
}

let shell = URL(filePath: "/bin/sh")

func isAlive(_ process: String) -> Bool {
    guard let id = Int32(process.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
    return kill(id, 0) == 0
}
