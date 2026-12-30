import CoreGraphics
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyNotch

@Suite("Pixel count")
struct PixelCountTests {
    let control: [UInt8] = [118, 232, 36, 255], sentinel: [UInt8] = [182, 36, 250, 255], grey: [UInt8] = [90, 90, 90, 255]

    func count(_ rows: [[[UInt8]]], padding: Int = 0) -> PixelCount {
        let width = rows.first?.count ?? 0
        let bytes = rows.flatMap { $0.flatMap { $0 } + [UInt8](repeating: 0xEE, count: padding) }
        return bytes.withUnsafeBytes {
            PixelCount(bgra: $0, width: width, height: rows.count, bytesPerRow: width * 4 + padding)
        }
    }

    @Test func countsEachColour() {
        let result = count([[control, control, grey], [control, sentinel, grey]])
        #expect(result == PixelCount(control: 3, sentinel: 1))
    }

    @Test func skipsTheRowPadding() {
        #expect(count([[control], [sentinel]], padding: 12) == PixelCount(control: 1, sentinel: 1))
    }

    @Test func toleratesColourManagementButNotOtherColours() {
        let shifted: [UInt8] = [118 - 40, 232 + 20, 36 + 40, 255], tooFar: [UInt8] = [118 - 60, 232, 36, 255]
        #expect(count([[shifted, tooFar]]) == PixelCount(control: 1, sentinel: 0))
    }

    @Test func theTwoColoursCannotBeConfused() {
        #expect(!ProbeColor.control.matches(red: 250, green: 36, blue: 182))
        #expect(!ProbeColor.sentinel.matches(red: 36, green: 232, blue: 118))
    }

    @Test func refusesABufferShorterThanItClaims() {
        let bytes = control
        let result = bytes.withUnsafeBytes { PixelCount(bgra: $0, width: 2, height: 2, bytesPerRow: 8) }
        #expect(result == PixelCount())
    }
}

@Suite("Stealth verdict")
struct StealthVerdictTests {
    // Control of 32 × 32 with the sentinel over its right half, at 2x.
    static let control = 4096, sentinel = 2048
    static let hidden = StealthObservation.counted(PixelCount(control: 4096, sentinel: 0))
    static let seen = StealthObservation.counted(PixelCount(control: 2048, sentinel: 2048))
    static let trace = StealthObservation.counted(PixelCount(control: 4040, sentinel: 56))
    static let noise = StealthObservation.counted(PixelCount(control: 4060, sentinel: 12))
    static let nothing = StealthObservation.counted(PixelCount())

    @Test(arguments: [
        ([hidden, hidden], .hidden),
        ([hidden, noise], .hidden),
        ([seen, hidden], .visible),
        ([hidden, seen], .visible),
        ([hidden, trace], .visible),
        ([seen, .failed], .visible),
        ([nothing, seen], .visible),
        ([hidden, .failed], .inconclusive(.captureFailed)),
        ([.failed, .failed], .inconclusive(.captureFailed)),
        ([], .inconclusive(.captureFailed)),
        ([hidden, nothing], .inconclusive(.controlMissing)),
        ([nothing, nothing], .inconclusive(.controlMissing)),
    ] as [([StealthObservation], StealthVerdict)])
    func table(observations: [StealthObservation], expected: StealthVerdict) {
        #expect(StealthVerdict.evaluate(observations, controlArea: Self.control, sentinelArea: Self.sentinel) == expected)
    }

    @Test func statusNeverPromisesMoreThanTheVerdict() {
        #expect(StealthVerdict.hidden.status == .hidden)
        #expect(StealthVerdict.visible.status == .notGuaranteed)
        guard case .inconclusive(let reason) = StealthVerdict.inconclusive(.noPermission).status else {
            Issue.record("expected an inconclusive status")
            return
        }
        #expect(!reason.isEmpty)
    }

    @Test func isRememberedPerBuild() throws {
        let suite = "NocthlyStealthTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let current = StealthVerdictStore(defaults: defaults, build: "25F71")
        #expect(current.verdict == nil)
        current.save(.hidden)
        #expect(current.verdict == .hidden)
        #expect(StealthVerdictStore(defaults: defaults, build: "25G10").verdict == nil)
        StealthVerdictStore(defaults: defaults, build: "25G10").save(.visible)
        #expect(current.verdict == .hidden)
        current.save(.inconclusive(.captureFailed))
        #expect(current.verdict == .hidden)
    }
}

@Suite("Stealth probe layout")
struct StealthProbeLayoutTests {
    @Test func capturesExactlyWhereTheSquaresAre() {
        let screen = CGRect(x: -1512, y: 200, width: 1512, height: 982)
        let visible = CGRect(x: -1512, y: 270, width: 1512, height: 879)
        let layout = StealthProbeLayout(screen: screen, visible: visible)
        #expect(visible.contains(layout.control))
        #expect(layout.control.contains(layout.sentinel))
        #expect(CGRect(origin: .zero, size: screen.size).contains(layout.capture))
        // From the display's top left back to screen coordinates.
        let back = CGRect(
            x: screen.minX + layout.capture.minX, y: screen.maxY - layout.capture.maxY,
            width: layout.capture.width, height: layout.capture.height
        )
        #expect(back.contains(layout.control))
        #expect(layout.pixels(in: layout.control, scale: 2) == 4096)
        #expect(layout.pixels(in: layout.sentinel, scale: 2) == 2048)
    }
}
