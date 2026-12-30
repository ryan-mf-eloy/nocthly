import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import NocthlyCore
import ScreenCaptureKit

/// Piece of a display to capture, in the display's own points, origin at its top left.
nonisolated struct StealthCaptureTarget: Sendable {
    var displayID: CGDirectDisplayID
    var rect: CGRect
    var scale: CGFloat
}

/// The two modern ways an app can record the screen, reduced to counting the probe colours.
nonisolated enum StealthCapture {
    enum Failure: Error { case displayNotFound, unreadableImage, timedOut }

    private static let deadline = Duration.seconds(4)

    static func screenshot(of target: StealthCaptureTarget) async -> StealthObservation {
        await observe {
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: try await filter(for: target), configuration: configuration(for: target)
            )
            return try count(in: image)
        }
    }

    static func stream(of target: StealthCaptureTarget) async -> StealthObservation {
        await observe {
            let frame = FirstFrame()
            let stream = SCStream(
                filter: try await filter(for: target), configuration: configuration(for: target), delegate: frame
            )
            try stream.addStreamOutput(
                frame, type: .screen, sampleHandlerQueue: DispatchQueue(label: "app.nocthly.stealth-probe")
            )
            try await stream.startCapture()
            let result: Result<PixelCount, any Error>
            do { result = .success(try await frame.value(within: .seconds(2))) } catch { result = .failure(error) }
            try? await stream.stopCapture()
            return try result.get()
        }
    }

    /// ScreenCaptureKit has been seen never to answer when the display sleeps, and cannot be cancelled.
    /// A late answer is then ignored instead of waited for.
    private static func observe(_ capture: @escaping @Sendable () async throws -> PixelCount) async -> StealthObservation {
        await withCheckedContinuation { continuation in
            let answered = MutexBox(false)
            let answer: @Sendable (StealthObservation) -> Void = { observation in
                let isFirst = answered.withLock { done in
                    defer { done = true }
                    return !done
                }
                if isFirst { continuation.resume(returning: observation) }
            }
            let timer = Task {
                try? await Task.sleep(for: deadline)
                answer(.failed)
            }
            Task {
                do { answer(.counted(try await capture())) } catch { answer(.failed) }
                timer.cancel()
            }
        }
    }

    private static func filter(for target: StealthCaptureTarget) async throws -> SCContentFilter {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == target.displayID }) else {
            throw Failure.displayNotFound
        }
        return SCContentFilter(display: display, excludingWindows: [])
    }

    private static func configuration(for target: StealthCaptureTarget) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = target.rect
        configuration.width = Int(target.rect.width * target.scale)
        configuration.height = Int(target.rect.height * target.scale)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.showsCursor = false
        return configuration
    }

    private static func count(in image: CGImage) throws -> PixelCount {
        let width = image.width, height = image.height, bytesPerRow = width * 4
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw Failure.unreadableImage }
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            // 32-bit little endian with alpha first is BGRA in memory.
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { throw Failure.unreadableImage }
        return pixels.withUnsafeBytes { PixelCount(bgra: $0, width: width, height: height, bytesPerRow: bytesPerRow) }
    }
}

/// Counts the first frame a stream delivers and hands the result to whoever waits for it.
private nonisolated final class FirstFrame: NSObject, SCStreamOutput, SCStreamDelegate, Sendable {
    private enum State: Sendable {
        case empty
        case waiting(CheckedContinuation<PixelCount, any Error>)
        case finished(Result<PixelCount, any Error>)
    }

    private let state = MutexBox<State>(.empty)

    func value(within limit: Duration) async throws -> PixelCount {
        let timer = Task {
            try await Task.sleep(for: limit)
            finish(.failure(StealthCapture.Failure.timedOut))
        }
        defer { timer.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            let ready = state.withLock { state -> Result<PixelCount, any Error>? in
                if case .finished(let result) = state { return result }
                state = .waiting(continuation)
                return nil
            }
            if let ready { continuation.resume(with: ready) }
        }
    }

    private func finish(_ result: Result<PixelCount, any Error>) {
        let waiting = state.withLock { state -> CheckedContinuation<PixelCount, any Error>? in
            switch state {
            case .finished: return nil
            case .empty:
                state = .finished(result)
                return nil
            case .waiting(let continuation):
                state = .finished(result)
                return continuation
            }
        }
        waiting?.resume(with: result)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // Idle and blank notifications carry no image.
        guard type == .screen, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let height = CVPixelBufferGetHeight(buffer), bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        finish(.success(PixelCount(
            bgra: UnsafeRawBufferPointer(start: base, count: bytesPerRow * height),
            width: CVPixelBufferGetWidth(buffer), height: height, bytesPerRow: bytesPerRow
        )))
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) { finish(.failure(error)) }
}
