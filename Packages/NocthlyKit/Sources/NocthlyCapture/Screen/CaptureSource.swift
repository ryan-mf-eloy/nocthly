import CoreGraphics
import CoreMedia
import Foundation
import NocthlyCore
import ScreenCaptureKit

/// A capture target resolved against what is on screen right now, without this app's windows.
struct CaptureSource {
    let filter: SCContentFilter
    /// Everything the filter shows, in points.
    let contentSize: CGSize
    let scale: CGFloat
    /// Part of a display, in its points from the top left corner.
    let region: CGRect?
    let isWindow: Bool
    /// Keeps the permission that comes with a choice in the picker of macOS.
    var choice: PickedContent?

    init(_ chosen: PickedContent) throws {
        filter = chosen.filter
        contentSize = filter.contentRect.size
        scale = max(1, CGFloat(filter.pointPixelScale))
        region = nil
        if case .window = chosen.target { isWindow = true } else { isWindow = false }
        choice = chosen
        guard contentSize.width > 0, contentSize.height > 0 else {
            throw isWindow ? CaptureError.windowUnavailable : CaptureError.displayUnavailable
        }
    }

    init(_ target: CaptureTarget) async throws {
        // Off-screen windows included, so that this app is listed even while its panel is hidden.
        let content = try await Self.content(onScreenWindowsOnly: false)
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        switch target {
        case .window(let id):
            guard let window = content.windows.first(where: { $0.windowID == id }),
                  window.owningApplication?.processID != ownProcess
            else { throw CaptureError.windowUnavailable }
            filter = SCContentFilter(desktopIndependentWindow: window)
            region = nil
            isWindow = true
        case .display(let id), .region(let id, _):
            guard let display = content.displays.first(where: { $0.displayID == id }) else { throw CaptureError.displayUnavailable }
            let own = content.applications.filter { $0.processID == ownProcess }
            filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            if case .region(_, let rect) = target { region = rect } else { region = nil }
            isWindow = false
        }
        contentSize = filter.contentRect.size
        scale = max(1, CGFloat(filter.pointPixelScale))
        guard contentSize.width > 0, contentSize.height > 0 else {
            throw isWindow ? CaptureError.windowUnavailable : CaptureError.displayUnavailable
        }
    }

    static func content(onScreenWindowsOnly: Bool) async throws -> SCShareableContent {
        do {
            return try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: onScreenWindowsOnly)
        } catch {
            throw CaptureError(screenCapture: error)
        }
    }

    // MARK: Configurations

    func stillConfiguration(showsCursor: Bool) throws -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        var size = contentSize
        if let region {
            guard let area = region.pixelAligned(scale: scale, within: CGRect(origin: .zero, size: contentSize)) else {
                throw CaptureError.emptyRegion
            }
            configuration.sourceRect = area
            size = area.size
        }
        let pixels = PixelSize(points: size, scale: scale)
        configuration.width = pixels.width
        configuration.height = pixels.height
        configuration.captureResolution = .best
        configuration.showsCursor = showsCursor
        // The image is the window itself, with its rounded corners transparent.
        configuration.ignoreShadowsSingleWindow = true
        return configuration
    }

    func recordingConfiguration(_ plan: RecordingPlan, settings: AppSettings.Capture) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        if let area = plan.sourceRect { configuration.sourceRect = area }
        configuration.width = plan.size.width
        configuration.height = plan.size.height
        configuration.captureResolution = .best
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(plan.framesPerSecond))
        configuration.queueDepth = 6
        configuration.showsCursor = settings.showsCursorInRecordings
        configuration.ignoreShadowsSingleWindow = true
        // A window may be resized while it is recorded; the frame of the video cannot change.
        configuration.scalesToFit = true
        configuration.preservesAspectRatio = isWindow
        configuration.capturesAudio = settings.recordsSystemAudio
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 2
        configuration.captureMicrophone = settings.recordsMicrophone
        return configuration
    }
}

extension CaptureError {
    /// Translates what ScreenCaptureKit reports into something a person can act on.
    init(screenCapture error: any Error) {
        if let known = error as? CaptureError {
            self = known
            return
        }
        self = switch (error as? SCStreamError)?.code {
        case .userDeclined, .missingEntitlements: .screenPermissionDenied
        case .failedToStartMicrophoneCapture: .microphonePermissionDenied
        case .noCaptureSource, .noWindowList: .windowUnavailable
        case .noDisplayList: .displayUnavailable
        default: .captureFailed(error.localizedDescription)
        }
    }
}

extension RecordingInterruption.Reason {
    init(screenCapture error: any Error) {
        self = switch (error as? SCStreamError)?.code {
        case .userStopped: .stoppedFromMenuBar
        case .userDeclined, .missingEntitlements: .permissionRevoked
        case .noCaptureSource, .noWindowList, .noDisplayList: .sourceClosed
        default: .failed(error.localizedDescription)
        }
    }
}
