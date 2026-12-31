import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDemo
import SwiftUI

/// Pictures and services for the scenes: nothing is read from disk or from the screen.
struct CaptureSamples {
    struct Shot {
        var item: CaptureItem
        var image: CGImage
    }

    let invoice: Shot
    let shots: [Shot]
    let demo: Shot
    let frames: [CGImage]
    let desktop: CGImage

    /// As wide as the display that takes the pictures lets it be.
    static let desktopSize = CGSize(width: 976, height: 640)

    init(now: Date = Date()) {
        func picture(_ view: some View, _ size: CGSize = CGSize(width: 720, height: 450), scale: CGFloat = 2) -> CGImage {
            let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height).clipped())
            renderer.scale = scale
            return renderer.cgImage ?? Self.blank
        }
        let calendar = Calendar.current
        func date(daysAgo days: Int, _ hour: Int, _ minute: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: -days, to: now) ?? now
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        func shot(_ name: String, _ image: CGImage, _ date: Date, text: String = "", duration: TimeInterval? = nil) -> Shot {
            let kind: CaptureItem.Kind = duration == nil ? .screenshot : .recording
            let url = URL(filePath: "/tmp/nocthly-scenes/\(name).\(duration == nil ? "png" : "mp4")")
            return Shot(item: CaptureItem(
                kind: kind, fileURL: url, createdAt: date, pixelWidth: image.width, pixelHeight: image.height,
                duration: duration, recognizedText: text
            ), image: image)
        }

        let invoiceText = L("Fatura 2041 Estúdio Aurora total", "Invoice 2041 Aurora Studio total")
        invoice = shot("invoice", picture(SampleInvoice()), date(daysAgo: 0, 14, 32), text: invoiceText)
        demo = shot("demo", picture(SampleDashboard(progress: 1), CGSize(width: 800, height: 450)), date(daysAgo: 0, 11, 5), duration: 48.6)
        frames = (0..<14).map { picture(SampleDashboard(progress: Double($0 + 1) / 14), CGSize(width: 800, height: 450), scale: 0.2) }
        shots = [
            invoice, demo,
            shot(
                "chat", picture(SampleChat(), CGSize(width: 420, height: 420)), date(daysAgo: 0, 9, 48),
                text: L("Pode mandar a fatura hoje?", "Can you send the invoice today?")
            ),
            shot("code", picture(SampleCode(), CGSize(width: 860, height: 380)), date(daysAgo: 0, 9, 12), text: "func total(of lines: [Line]) -> Decimal"),
            shot("landscape", picture(SampleLandscape()), date(daysAgo: 1, 18, 20)),
            shot("slide", picture(SampleSlide(), CGSize(width: 800, height: 450)), date(daysAgo: 1, 16, 2), duration: 734),
            shot("dashboard", picture(SampleDashboard(progress: 1), CGSize(width: 640, height: 480)), date(daysAgo: 1, 10, 41), text: L("Receita Clientes", "Revenue Customers")),
            shot("slide-2", picture(SampleSlide()), date(daysAgo: 4, 15, 30), text: L("Plano do trimestre", "Quarter plan")),
        ]
        desktop = picture(SampleDesktop(), Self.desktopSize)
    }

    private static var blank: CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let image = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage() else { preconditionFailure("A one-pixel bitmap can always be made") }
        return image
    }

    // MARK: Services

    func services(
        shots: [Shot]? = nil, captures: (any CapturesRepository)? = nil, screen: PermissionStatus = .granted,
        recordingSince start: Date? = nil
    ) -> AppServices {
        var services = AppServices.demo()
        let repository = DemoCaptures()
        (shots ?? self.shots).forEach { repository.save($0.item) }
        services.captures = captures ?? repository
        services.permissions = SamplePermissions(screen: screen)
        services.capture = SampleCapture(start: start)
        return services
    }

    func thumbnails() -> ThumbnailStore {
        let images = Dictionary(shots.map { ($0.item.fileURL, $0.image) }) { first, _ in first }
        return ThumbnailStore(decode: { item, _ in images[item.fileURL] }, stamp: { _ in .distantPast })
    }

    /// Where the word of the search scene is in the pictures, as fractions of their sizes.
    func words() -> WordFinder {
        let places: [URL: [FoundWord]] = [
            invoice.item.fileURL: [
                FoundWord(text: L("Fatura 2041", "Invoice 2041"), box: CGRect(x: 0.05, y: 0.155, width: 0.225, height: 0.075)),
            ],
            shots[2].item.fileURL: [
                FoundWord(text: L("fatura", "invoice"), box: CGRect(x: 0.385, y: 0.41, width: 0.14, height: 0.055)),
            ],
        ]
        return WordFinder { places[$0] ?? [] }
    }

    func media() -> RecordingMedia {
        let (poster, frames) = (demo.image, frames)
        return RecordingMedia(
            poster: { _ in poster }, filmstrip: { _, _ in frames },
            trim: { item, _, _, progress in
                progress(0.62)
                try await Task.sleep(for: .seconds(3600))
                return item
            },
            makesPlayer: false
        )
    }

    static let display = CaptureDisplay(id: 1, frame: CGRect(origin: .zero, size: desktopSize), scale: 2)

    static var windows: [CapturableWindow] {
        [
            CapturableWindow(
                id: 1, title: L("Fatura 2041", "Invoice 2041"), appName: L("Pré-Visualização", "Preview"), bundleID: "com.apple.Preview",
                frame: SampleDesktop.front
            ),
            CapturableWindow(id: 2, title: L("Conversa", "Chat"), appName: L("Mensagens", "Messages"), bundleID: "com.apple.MobileSMS", frame: SampleDesktop.back),
        ]
    }
}

private struct SamplePermissions: PermissionsService {
    var screen: PermissionStatus
    func status(of kind: PermissionKind) async -> PermissionStatus { kind == .screenRecording ? screen : .granted }
    func request(_ kind: PermissionKind) async -> PermissionStatus { await status(of: kind) }
    func openSettings(for kind: PermissionKind) async {}
}

private struct SampleCapture: CaptureService {
    var start: Date?
    func windows() async throws -> [CapturableWindow] { [] }
    func screenshot(_ target: CaptureTarget, showsCursor: Bool) async throws -> Data { Data() }
    func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) async throws {}
    func stopRecording() async throws -> CaptureItem { throw CaptureError.notRecording }
    func recordingState() -> AsyncStream<RecordingState> {
        AsyncStream { continuation in
            continuation.yield(start.map { .recording(startedAt: $0) } ?? .idle)
            continuation.finish()
        }
    }
    func recognizeText(in imageData: Data) async throws -> String { "" }
}

/// Never answers, or always fails.
struct SampleBrokenCaptures: CapturesRepository {
    var fails: Bool
    func captures(limit: Int) async throws -> [CaptureItem] {
        if fails { throw SampleError() }
        try await Task.sleep(for: .seconds(600))
        return []
    }
    func save(_ item: CaptureItem) async throws {}
    func delete(id: UUID, deletingFile: Bool) async throws {}
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }

    private struct SampleError: LocalizedError {
        var errorDescription: String? { L("O disco pode estar cheio.", "The disk may be full.") }
    }
}
