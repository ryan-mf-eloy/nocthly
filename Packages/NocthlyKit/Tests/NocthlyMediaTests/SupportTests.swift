import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMedia

@Suite struct LineSplitterTests {
    @Test func putsALineTogetherFromItsPieces() {
        var splitter = LineSplitter()
        #expect(splitter.append(Data("{\"a\":".utf8)).isEmpty)
        #expect(splitter.append(Data("1}\n{\"b\":2}\n\n{".utf8)) == [Data("{\"a\":1}".utf8), Data("{\"b\":2}".utf8)])
        #expect(splitter.append(Data("}".utf8)).isEmpty)
        #expect(splitter.finish() == Data("{}".utf8))
        #expect(splitter.finish() == nil)
    }

    @Test func keepsAVeryLongLineWhole() {
        let line = Data(repeating: 0x61, count: 3_000_000)
        var splitter = LineSplitter(), lines: [Data] = [], rest = line[...]
        while !rest.isEmpty {
            lines += splitter.append(Data(rest.prefix(65_536)))
            rest = rest.dropFirst(65_536)
        }
        #expect(lines.isEmpty)
        #expect(splitter.append(Data([0x0A])) == [line])
    }

    @Test func aLineWithoutEndDoesNotFillTheMemory() {
        var splitter = LineSplitter(limit: 4)
        #expect(splitter.append(Data("abcdefgh".utf8)).isEmpty)
        #expect(splitter.append(Data("ij\nkl\n".utf8)) == [Data("abcd".utf8), Data("kl".utf8)])
    }
}

@Suite struct PictureShapeTests {
    @Test func readsAPNG() throws {
        #expect(PictureShape.of(picture(160, 90)) == 160.0 / 90)
        #expect(PictureShape.of(picture(60, 60)) == 1)
    }

    @Test func readsAJPEGPastItsOtherSegments() {
        // The marks of the file, one unknown segment, and then the frame: 720 lines of 1280 points.
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 2, 0xFF, 0xFF, 0xC4, 0, 3, 9, 0xFF, 0xC2, 0, 11, 8, 0x02, 0xD0, 0x05, 0x00, 3])
        #expect(PictureShape.of(jpeg) == 1280.0 / 720)
        #expect(PictureShape.of(Data([0, 0]) + jpeg.dropFirst(0)) == nil)
        // As a part of something bigger, whose first byte is not at 0.
        #expect(PictureShape.of((Data([7, 7]) + jpeg).dropFirst(2)) == 1280.0 / 720)
    }

    @Test func givesUpOnWhatIsNoPicture() {
        for bytes in [[], [0xFF, 0xD8], [0xFF, 0xD8, 0xFF, 0xE0, 0xFF, 0xFF, 0, 0, 0, 0, 0, 0], Array("hello".utf8)] as [[UInt8]] {
            #expect(PictureShape.of(Data(bytes)) == nil)
        }
        #expect(PictureShape.of(picture(10, 0)) == nil)
    }
}

@Suite struct ProgramTests {
    @Test func deliversEverythingItWritesAndHowItEnded() async throws {
        let answer = await Program.run(shell, ["-c", "printf 'one\\ntwo'; printf wrong >&2; exit 3"], within: .seconds(20))
        #expect(answer?.end == .code(3))
        #expect(answer?.output == Data("one\ntwo".utf8))
        #expect(answer?.errors == Data("wrong".utf8))
    }

    @Test func losesNothingOfALongOutput() async throws {
        let answer = await Program.run(shell, ["-c", "head -c 3000000 /dev/zero"], within: .seconds(20))
        #expect(answer?.output.count == 3_000_000)
    }

    @Test func inheritsOnlyWhatAProgramOfTheSystemNeeds() async throws {
        setenv("NOCTHLY_TEST_PRIVATE", "yes", 1)
        let answer = await Program.run(shell, ["-c", "echo \"$NOCTHLY_TEST_PRIVATE$PATH\""], within: .seconds(20))
        #expect(answer?.output == Data("/usr/bin:/bin\n".utf8))
    }

    @Test func aProgramThatIsNotThereIsNoAnswer() async {
        #expect(await Program.run(URL(filePath: "/nowhere/perl"), [], within: .seconds(20)) == nil)
    }

    @Test func endsOneThatTakesTooLong() async {
        let answer = await Program.run(shell, ["-c", "exec sleep 600"], within: .milliseconds(100))
        // On Linux the program is born deaf to SIGTERM when it is started from a thread of Dispatch.
        #expect([.signal(SIGTERM), .signal(SIGKILL)].contains(answer?.end))
    }

    @Test func endsOneThatDoesNotListen() async throws {
        let program = try TestProgram("trap '' TERM\necho $$ > \"$1/id\"\nwhile :; do sleep 0.05; done")
        defer { program.remove() }
        let running = Task { await Program.run(shell, [program.script.path, program.folder.path], within: .seconds(600)) }
        await eventually { isAlive(program.read("id")) }
        // The caller gave up, which is what happens when the player is switched off.
        running.cancel()
        #expect(await running.value?.end == .signal(SIGKILL))
        #expect(!isAlive(program.read("id")))
    }

    @Test func doesNotWaitForWhatTheProgramLeftBehind() async {
        let start = ContinuousClock.now
        // It keeps the output open. What it closes is how Foundation learns, on Linux, that a program ended.
        let script = "use POSIX; $| = 1; POSIX::close($_) for 3..4_095; if (!fork) { close STDERR; sleep 90; exit } print qq(done\\n);"
        let answer = await Program.run(URL(filePath: "/usr/bin/perl"), ["-e", script], within: .seconds(80))
        #expect(answer?.output == Data("done\n".utf8))
        #expect(ContinuousClock.now - start < .seconds(60))
    }
}
