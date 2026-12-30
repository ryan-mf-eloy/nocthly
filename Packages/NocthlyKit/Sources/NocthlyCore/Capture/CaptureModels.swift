import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public enum CaptureTarget: Hashable, Sendable {
    case display(id: UInt32)
    case window(id: UInt32)
    /// Rect in the display's points, origin at the top left.
    case region(displayID: UInt32, rect: CGRect)
}

public struct CapturableWindow: Hashable, Identifiable, Sendable {
    public var id: UInt32
    public var title: String
    public var appName: String
    public var bundleID: String
    public var frame: CGRect
    public init(id: UInt32, title: String, appName: String, bundleID: String, frame: CGRect) {
        self.id = id
        self.title = title
        self.appName = appName
        self.bundleID = bundleID
        self.frame = frame
    }
}

public struct CaptureItem: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case screenshot, recording }
    public var id: UUID
    public var kind: Kind
    public var fileURL: URL
    public var createdAt: Date
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Recordings only.
    public var duration: TimeInterval?
    public var recognizedText: String

    public init(
        id: UUID = UUID(), kind: Kind, fileURL: URL, createdAt: Date = Date(),
        pixelWidth: Int, pixelHeight: Int, duration: TimeInterval? = nil, recognizedText: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.fileURL = fileURL
        self.createdAt = createdAt
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.recognizedText = recognizedText
    }
}

public protocol CapturesRepository: Sendable {
    func captures(limit: Int) async throws -> [CaptureItem]
    func save(_ item: CaptureItem) async throws
    /// Forgets the capture. The file is only removed when `deletingFile` is true.
    func delete(id: UUID, deletingFile: Bool) async throws
    func changes() -> AsyncStream<Void>
}

public enum RecordingState: Hashable, Sendable {
    case idle
    case recording(startedAt: Date)
    case finishing
}

/// Nocthly's own windows are always left out of what this captures.
public protocol CaptureService: Sendable {
    func windows() async throws -> [CapturableWindow]
    /// PNG data.
    func screenshot(_ target: CaptureTarget, showsCursor: Bool) async throws -> Data
    func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) async throws
    func stopRecording() async throws -> CaptureItem
    func recordingState() -> AsyncStream<RecordingState>
    func recognizeText(in imageData: Data) async throws -> String
}
