import AppKit
import ImageIO
import NocthlyCore
import SwiftUI

/// An image from the web or a file, decoded at the size it is shown and kept in memory.
public struct AsyncRemoteImage<Placeholder: View>: View {
    private struct Request: Hashable {
        var url: URL?
        var pixels: Int
    }

    private enum Phase {
        case waiting, loading, failed
        case loaded(NSImage)
    }

    private let request: Request
    private let contentMode: ContentMode
    private let needsClick: Bool
    private let placeholder: (Bool) -> Placeholder
    @State private var phase: Phase
    @State private var clicked: URL?

    /// - Parameters:
    ///   - url: https, a file or a picture inside the address itself (`InlineImage`). Anything else shows the placeholder.
    ///   - maximumSide: longest side on screen, in points. Bigger images are reduced while decoding.
    ///   - needsClick: shows the placeholder until it is clicked, for addresses that somebody else wrote.
    ///   - placeholder: receives true while nothing is on its way: loading has failed or waits for a click.
    public init(
        url: URL?, maximumSide: CGFloat = 320, contentMode: ContentMode = .fill, needsClick: Bool = false,
        @ViewBuilder placeholder: @escaping (Bool) -> Placeholder
    ) {
        // Twice the points is enough for every Mac display.
        request = Request(url: url, pixels: Int(maximumSide * 2))
        self.contentMode = contentMode
        self.needsClick = needsClick
        self.placeholder = placeholder
        let cached = url.flatMap { RemoteImages.shared.cached($0, pixels: Int(maximumSide * 2)) }
        _phase = State(initialValue: cached.map(Phase.loaded) ?? (needsClick ? .waiting : .loading))
    }

    public var body: some View {
        Group {
            switch phase {
            case .loaded(let image):
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            case .waiting:
                placeholder(true)
                    .contentShape(Rectangle())
                    .onTapGesture { clicked = request.url }
                    .accessibilityAction(named: L("Carregar imagem", "Load image")) { clicked = request.url }
            case .loading:
                placeholder(false)
            case .failed:
                placeholder(true)
            }
        }
        .task(id: mayLoad ? request : nil) { await load() }
    }

    private var mayLoad: Bool { !needsClick || clicked == request.url }

    private func load() async {
        guard let url = request.url else {
            phase = .failed
            return
        }
        if let cached = RemoteImages.shared.cached(url, pixels: request.pixels) {
            phase = .loaded(cached)
            return
        }
        guard mayLoad else {
            phase = .waiting
            return
        }
        phase = .loading
        do {
            let image = try await RemoteImages.shared.load(url, pixels: request.pixels)
            guard !Task.isCancelled else { return }
            withAnimation(NMotion.fade) { phase = .loaded(image) }
        } catch {
            if !Task.isCancelled { phase = .failed }
        }
    }
}

extension AsyncRemoteImage where Placeholder == RemoteImagePlaceholder {
    /// With a quiet grey placeholder.
    public init(url: URL?, maximumSide: CGFloat = 320, contentMode: ContentMode = .fill, needsClick: Bool = false) {
        self.init(url: url, maximumSide: maximumSide, contentMode: contentMode, needsClick: needsClick) { RemoteImagePlaceholder(hasFailed: $0) }
    }
}

/// Grey surface; a photo symbol once loading has failed.
public struct RemoteImagePlaceholder: View {
    let hasFailed: Bool

    public var body: some View {
        NTheme.surface.overlay {
            if hasFailed {
                Image(systemName: "photo").imageScale(.small).foregroundStyle(NTheme.textTertiary)
            }
        }
    }
}

/// Loads each image once, however many views ask for it.
final class RemoteImages {
    static let shared = RemoteImages()

    private let cache = NSCache<NSString, NSImage>()
    private var running: [NSString: Task<NSImage, any Error>] = [:]

    init() {
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    func cached(_ url: URL, pixels: Int) -> NSImage? {
        cache.object(forKey: Self.key(url, pixels))
    }

    func load(_ url: URL, pixels: Int) async throws -> NSImage {
        let key = Self.key(url, pixels)
        if let image = cache.object(forKey: key) { return image }
        if let task = running[key] { return try await task.value }
        let task = Task { try await RemoteImageLoader.load(url, pixels: pixels) }
        running[key] = task
        defer { running[key] = nil }
        let image = try await task.value
        cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height) * 4)
        return image
    }

    private static func key(_ url: URL, _ pixels: Int) -> NSString {
        // The address of an inline picture is the whole picture.
        url.isInlineImage ? "\(pixels)|data|\(url.absoluteString.hashValue)" as NSString : "\(pixels)|\(url.absoluteString)" as NSString
    }
}

nonisolated enum RemoteImageLoader {
    static let maximumBytes = 25 * 1024 * 1024

    /// No cookies and no disk cache: these addresses come from other people's servers.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    /// Downloads and decodes outside the main actor.
    @concurrent
    static func load(_ url: URL, pixels: Int) async throws -> NSImage {
        if url.isFileURL { return try decode(CGImageSourceCreateWithURL(url as CFURL, nil), pixels: pixels) }
        if url.isInlineImage { return try decode(InlineImage.source(of: url), pixels: pixels) }
        guard url.scheme?.lowercased() == "https" else { throw URLError(.unsupportedURL) }
        let (file, response) = try await session.download(for: URLRequest(url: url))
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false else {
            throw URLError(.badServerResponse)
        }
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maximumBytes else { throw URLError(.dataLengthExceedsMaximum) }
        return try decode(CGImageSourceCreateWithURL(file as CFURL, nil), pixels: pixels)
    }

    private static func decode(_ source: CGImageSource?, pixels: Int) throws -> NSImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw URLError(.cannotDecodeContentData)
        }
        return NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
    }
}
