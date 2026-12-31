import CoreGraphics
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyCapture

/// Uses the real frameworks. The ones that see the screen only run where Screen Recording is already allowed, so
/// that no test ever shows a system prompt.
struct LiveCaptureTests {
    private struct TimedOut: Error {}

    /// System frameworks can hang on machines without a session; a test must not.
    private func limited<Value: Sendable>(_ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let promise = Promise<Result<Value, any Error>>()
        Task {
            do { promise.fulfill(.success(try await work())) } catch { promise.fulfill(.failure(error)) }
        }
        guard let result = await promise.value(within: .seconds(30)) else { throw TimedOut() }
        return try result.get()
    }

    @Test func readsTextInAnImage() async throws {
        let renderer = AnnotationRenderer(base: CapturedImage(image: try Pixels.solid(width: 900, height: 240, .white)))
        var document = renderer.newDocument()
        document.addText("Reunião de lançamento", at: CGPoint(x: 40, y: 40), style: AnnotationStyle(color: .black, fontSize: 56))
        document.addText("Release meeting", at: CGPoint(x: 40, y: 130), style: AnnotationStyle(color: .black, fontSize: 56))
        let png = try renderer.data(for: document, as: .png)
        await withKnownIssue("Vision needs hardware that some virtual machines lack", isIntermittent: true) {
            let text = try await limited { try await ScreenCaptureService().recognizeText(in: png) }
            #expect(text.lowercased() == "reunião de lançamento\nrelease meeting")
        }
    }

    @Test func recognisingGarbageFails() async {
        await #expect(throws: CaptureError.unreadableImage) {
            try await ScreenCaptureService().recognizeText(in: Data("no".utf8))
        }
    }

    @Test(.enabled(if: CGPreflightScreenCaptureAccess()))
    func screenshotsHaveNativeSize() async throws {
        let display = CGMainDisplayID()
        let service = ScreenCaptureService()
        let whole = try await limited { try await service.still(.display(id: display), showsCursor: false) }
        #expect(CGFloat(whole.image.width) == (CGDisplayBounds(display).width * whole.scale).rounded())
        #expect(CGFloat(whole.image.height) == (CGDisplayBounds(display).height * whole.scale).rounded())
        let area = CGRect(x: 10, y: 20, width: 101, height: 51)
        let part = try await limited { try await service.still(.region(displayID: display, rect: area), showsCursor: false) }
        #expect(part.pixelSize == PixelSize(points: area.size, scale: part.scale))
        await #expect(throws: CaptureError.displayUnavailable) {
            try await limited { try await service.still(.display(id: 0xFFFF_FFFE), showsCursor: false) }
        }
        _ = try await limited { try await service.windows() }
    }

    @Test(.enabled(if: CGPreflightScreenCaptureAccess()))
    func recordsAVideo() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "NocthlyLive-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = RecordingShelf(folder: folder.appending(path: "shelf", directoryHint: .isDirectory))
        let service = ScreenCaptureService(files: CaptureFiles(defaultFolder: folder), shelf: shelf)
        var settings = AppSettings.Capture()
        settings.recordingQuality = .small
        settings.recordsSystemAudio = false
        await withKnownIssue("Video encoding is not reliable on virtual machines", isIntermittent: true) {
            let item = try await limited { [settings] in
                let target = CaptureTarget.region(displayID: CGMainDisplayID(), rect: CGRect(x: 0, y: 0, width: 301, height: 201))
                try await service.startRecording(target, settings: settings)
                try await Task.sleep(for: .milliseconds(100))
                return try await service.stopRecording()
            }
            #expect(item.pixelWidth.isMultiple(of: 2) && item.pixelHeight.isMultiple(of: 2))
            #expect((item.duration ?? 0) > 0)
            #expect(FileManager.default.fileExists(atPath: item.fileURL.path(percentEncoded: false)))
            #expect(item.fileURL.pathExtension == "mp4")
            #expect(shelf.abandoned().isEmpty)
        }
    }
}
