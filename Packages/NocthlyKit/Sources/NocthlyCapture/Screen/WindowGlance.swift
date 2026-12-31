import AppKit
import CoreGraphics
import Foundation
import NocthlyCore
import ScreenCaptureKit

extension ScreenCaptureService: WindowWatching {
    public func allWindows() async -> [WindowSnapshot] {
        var bundles: [pid_t: String] = [:]
        func bundle(_ process: pid_t) -> String {
            if let known = bundles[process] { return known }
            let bundle = NSRunningApplication(processIdentifier: process)?.bundleIdentifier ?? ""
            bundles[process] = bundle
            return bundle
        }
        func windows(_ options: CGWindowListOption) -> [WindowSnapshot] {
            let list = CGWindowListCopyWindowInfo([options, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            return list.compactMap { window in
                guard let id = (window[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                      let process = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                      process != ProcessInfo.processInfo.processIdentifier,
                      let bounds = window[kCGWindowBounds as String] as? [String: Any],
                      let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                      (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0
                else { return nil }
                return WindowSnapshot(
                    id: id, title: window[kCGWindowName as String] as? String ?? "", bundleID: bundle(process), frame: frame,
                    isOnScreen: (window[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false,
                    layer: (window[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
                )
            }
        }
        // Only the list of what is on screen promises an order.
        let visible = windows(.optionOnScreenOnly), known = Set(visible.map(\.id))
        return visible + windows(.optionAll).filter { !known.contains($0.id) }
    }

    public func glance(at window: UInt32, width: Int) async throws -> GreyImage {
        let source = try await CaptureSource(.window(id: window))
        let configuration = try source.stillConfiguration(showsCursor: false)
        let width = min(width, configuration.width)
        let height = max(1, Int((Double(width) * source.contentSize.height / source.contentSize.width).rounded()))
        configuration.width = width
        configuration.height = height
        configuration.scalesToFit = true
        configuration.captureResolution = .nominal
        let image: CGImage
        do {
            image = try await SCScreenshotManager.captureImage(contentFilter: source.filter, configuration: configuration)
        } catch {
            throw CaptureError(screenCapture: error)
        }
        guard let grey = GreyImage(image, width: width, height: height) else { throw CaptureError.unreadableImage }
        return grey
    }
}

extension GreyImage {
    init?(_ image: CGImage, width: Int, height: Int) {
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { return nil }
        self.init(width: width, height: height, pixels: pixels)
    }
}
