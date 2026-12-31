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

    @Test func aScreenshotShowsItselfAndSaysIfItWasCopied() {
        speaking(.portuguese) {
            let copied = CapturePeeks.screenshot(shot, isOnClipboard: true)
            #expect(copied.title == "Copiada")
            #expect(copied.picture == Peek.Picture(url: shot.fileURL, ratio: 1.6, duration: nil))
            #expect(copied.actions.map(\.title) == ["Anotar", "Copiar o texto", "Perguntar ao assistente"])
            #expect(CapturePeeks.screenshot(shot, isOnClipboard: false).title == "Salva")
        }
        speaking(.english) {
            #expect(CapturePeeks.screenshot(shot, isOnClipboard: true).title == "Copied")
        }
    }

    @Test func aRecordingShowsHowLongItIs() {
        speaking(.english) {
            let peek = CapturePeeks.recording(video)
            #expect(peek.title == "Video saved")
            #expect(peek.picture?.duration == 72.4)
            #expect(peek.actions.map(\.title) == ["Watch and cut", "Copy", "Show in Finder"])
            #expect(peek.route == .captures(capture: video.id))
        }
    }

    @Test func theTextOfAnImageIsShownInOneLine() {
        speaking(.english) {
            #expect(CapturePeeks.text("Invoice 2041\nTotal 14,150", of: shot).message == "Invoice 2041 Total 14,150")
            #expect(CapturePeeks.text(String(repeating: "word ", count: 90), of: shot).message.count == 111)
            #expect(CapturePeeks.text("", of: shot).title == "No text in the image")
        }
    }

    @Test func anotherFolderIsNamed() {
        speaking(.portuguese) {
            #expect(CapturePeeks.savedElsewhere(shot).message == "A pasta escolhida não está disponível. Usei “tmp/Nocthly”.")
        }
    }

    @Test(arguments: AppLanguage.allCases)
    func everyNoticeIsCompleteAndHasOneMainAction(language: AppLanguage) {
        speaking(language) {
            let error = CaptureError.captureFailed("x")
            let pictures = [
                CapturePeeks.screenshot(shot, isOnClipboard: true), CapturePeeks.screenshot(shot, isOnClipboard: false),
                CapturePeeks.edited(shot), CapturePeeks.recording(video), CapturePeeks.recovered(video), CapturePeeks.cut(video),
            ]
            for peek in pictures {
                #expect(!peek.title.isEmpty)
                #expect(peek.actions.allSatisfy { $0.symbol != nil && !$0.title.isEmpty }, "a drawing without a name cannot be heard")
            }
            let peeks = [
                CapturePeeks.savedElsewhere(shot),
                CapturePeeks.interrupted(RecordingInterruption(reason: .sourceClosed, item: video)), CapturePeeks.screenPermission(canPick: true), CapturePeeks.systemPickerShows(),
                CapturePeeks.microphonePermission(), CapturePeeks.notCaptured(error), CapturePeeks.notRecorded(error),
                CapturePeeks.recordingNotSaved(error), CapturePeeks.notSaved(error, isOnClipboard: true),
                CapturePeeks.notSaved(error, isOnClipboard: false), CapturePeeks.notFinished(error), CapturePeeks.notCopied(error),
            ]
            for peek in peeks {
                #expect(!peek.title.isEmpty)
                #expect(!peek.message.isEmpty || !peek.actions.isEmpty)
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
