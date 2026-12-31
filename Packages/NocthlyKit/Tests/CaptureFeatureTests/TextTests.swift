import Foundation
import NocthlyCapture
import NocthlyCore
import Testing
@testable import CaptureFeature

@MainActor
private func speaking<Result>(_ language: AppLanguage, _ body: () throws -> Result) rethrows -> Result {
    let before = AppLanguage.current
    AppLanguage.current = language
    defer { AppLanguage.current = before }
    return try body()
}

@MainActor
@Suite struct CaptureTextTests {
    @Test(arguments: [(0, "0:00"), (7.9, "0:07"), (65, "1:05"), (765, "12:45"), (3723, "1:02:03"), (-4, "0:00"), (.infinity, "0:00")] as [(TimeInterval, String)])
    func durations(seconds: TimeInterval, text: String) { #expect(CaptureText.duration(seconds) == text) }

    @Test func tenthsUseTheDecimalMarkOfTheLanguage() {
        #expect(speaking(.portuguese) { CaptureText.preciseDuration(67.45) } == "1:07,4")
        #expect(speaking(.english) { CaptureText.preciseDuration(67.45) } == "1:07.4")
    }

    @Test func spokenDurations() {
        #expect(speaking(.portuguese) { CaptureText.spokenDuration(61) } == "1 minuto e 1 segundo")
        #expect(speaking(.portuguese) { CaptureText.spokenDuration(120) } == "2 minutos")
        #expect(speaking(.english) { CaptureText.spokenDuration(12) } == "12 seconds")
    }

    @Test func days() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 14, hour: 10)))
        let yesterday = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 13, hour: 23, minute: 59)))
        #expect(speaking(.portuguese) { CaptureText.day(now, now: now, calendar: calendar) } == "Hoje")
        #expect(speaking(.english) { CaptureText.day(yesterday, now: now, calendar: calendar) } == "Yesterday")
        let older = try #require(calendar.date(from: DateComponents(year: 2025, month: 12, day: 2, hour: 12)))
        let text = speaking(.english) { CaptureText.day(older, now: now, calendar: calendar) }
        #expect(text.contains("December"))
        #expect(text.contains("2025"))
    }
}

@MainActor
@Suite struct CapturePeeksTests {
    private let shot = CaptureItem(
        kind: .screenshot, fileURL: URL(filePath: "/tmp/Nocthly/a.png"), pixelWidth: 1440, pixelHeight: 900
    )
    private let video = CaptureItem(
        kind: .recording, fileURL: URL(filePath: "/tmp/Nocthly/a.mp4"), pixelWidth: 1920, pixelHeight: 1080, duration: 72.4
    )

    @Test func aScreenshotSaysWhereItIs() {
        speaking(.portuguese) {
            let copied = CapturePeeks.screenshot(shot, isOnClipboard: true)
            #expect(copied.title == "Captura salva")
            #expect(copied.message == "1440 × 900, pronta para colar.")
            #expect(copied.actions.map(\.title) == ["Editar", "Mostrar no Finder"])
            #expect(CapturePeeks.screenshot(shot, isOnClipboard: false).message == "1440 × 900")
        }
        speaking(.english) {
            #expect(CapturePeeks.screenshot(shot, isOnClipboard: true).message == "1440 × 900, ready to paste.")
        }
    }

    @Test func aRecordingSaysHowLongItIs() {
        speaking(.english) {
            let peek = CapturePeeks.recording(video)
            #expect(peek.title == "Recording saved")
            #expect(peek.message == "1:12 · 1920 × 1080")
            #expect(peek.actions.map(\.title) == ["Open", "Copy", "Show in Finder"])
            #expect(peek.route == .captures(capture: video.id))
        }
    }

    @Test func anotherFolderIsNamed() {
        speaking(.portuguese) {
            #expect(CapturePeeks.savedElsewhere(shot).message == "A pasta escolhida não está disponível. Usei “Nocthly”, em Imagens.")
        }
    }

    @Test(arguments: AppLanguage.allCases)
    func everyNoticeIsCompleteAndHasOneMainAction(language: AppLanguage) {
        speaking(language) {
            let error = CaptureError.captureFailed("x")
            let peeks = [
                CapturePeeks.screenshot(shot, isOnClipboard: true), CapturePeeks.recording(video), CapturePeeks.savedElsewhere(shot),
                CapturePeeks.interrupted(RecordingInterruption(reason: .sourceClosed, item: video)), CapturePeeks.screenPermission(),
                CapturePeeks.microphonePermission(), CapturePeeks.notCaptured(error), CapturePeeks.notRecorded(error),
                CapturePeeks.recordingNotSaved(error), CapturePeeks.notSaved(error, isOnClipboard: true),
                CapturePeeks.notSaved(error, isOnClipboard: false), CapturePeeks.notCopied(error),
            ]
            for peek in peeks {
                #expect(!peek.title.isEmpty)
                #expect(!peek.message.isEmpty)
                #expect(!(peek.title + peek.message).contains("!"))
                #expect(peek.actions.isEmpty || peek.actions.count(where: \.isPrimary) == 1)
                #expect(peek.actions.allSatisfy { CapturePeeks.ActionID(rawValue: $0.id) != nil })
            }
        }
    }
}

@MainActor
@Suite struct CaptureScenesTests {
    @Test func everySceneHasANameOfItsOwn() {
        let names = CaptureScenes.all().map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0.hasPrefix("capture-") })
    }
}
