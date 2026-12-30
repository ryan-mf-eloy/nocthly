import Foundation
import NocthlyCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Captures the meeting window and keeps only the images that show something new.
actor ScreenWatcher {
    struct Tuning: Hashable, Sendable {
        /// Below this the picture is the same: compression noise, a pointer, a blinking cursor.
        var same = 0.04
        /// Above this the picture is another one, whatever the text says.
        var different = 0.3
        /// Moving faces change some of the picture. Reading its text to find out is not free, so not on every tick.
        var clearlyMoved = 0.12
        var textCheckInterval: TimeInterval = 15
        init() {}
    }

    private let meetingID: UUID
    private let capture: any CaptureService
    private let meetings: any MeetingsRepository
    private let tools: MeetingScreenTools
    private let clock: any MeetingClock
    private let tuning: Tuning

    private var savedHash: PerceptualHash?
    private var savedText = ""
    private var lastTextCheck = Date.distantPast
    private var isCapturing = false

    init(
        meetingID: UUID, capture: any CaptureService, meetings: any MeetingsRepository, tools: MeetingScreenTools,
        clock: any MeetingClock, tuning: Tuning = Tuning()
    ) {
        self.meetingID = meetingID
        self.capture = capture
        self.meetings = meetings
        self.tools = tools
        self.clock = clock
        self.tuning = tuning
    }

    /// Saves an image if the screen really changed since the last saved one. `nil` when there is nothing new to keep.
    func captureIfChanged(bundleID: String?, title: String?, elapsed: @Sendable () -> TimeInterval) async throws -> MeetingShot? {
        // A slow capture is not joined by a second one.
        guard !isCapturing else { return nil }
        isCapturing = true
        defer { isCapturing = false }

        guard let image = try await screenshot(bundleID: bundleID, title: title, isAutomatic: true) else { return nil }
        let time = elapsed()
        guard let hash = hash(of: image) else { return nil }
        var text: String?
        if let savedHash {
            let distance = hash.distance(to: savedHash)
            if distance < tuning.same { return nil }
            if distance < tuning.different {
                let now = clock.now()
                if distance < tuning.clearlyMoved, now.timeIntervalSince(lastTextCheck) < tuning.textCheckInterval { return nil }
                lastTextCheck = now
                let recognized = await recognize(image)
                // The same words with a different picture is somebody moving in their camera.
                if Self.saysTheSame(recognized, savedText) { return nil }
                text = recognized
            }
        }
        try Task.checkCancellation()
        return try await save(image, hash: hash, text: text, time: time)
    }

    /// Saves an image because the person asked for it.
    func captureNow(bundleID: String?, title: String?, elapsed: @Sendable () -> TimeInterval) async throws -> MeetingShot {
        guard let image = try await screenshot(bundleID: bundleID, title: title, isAutomatic: false) else {
            throw MeetingError.windowNotFound
        }
        return try await save(image, hash: hash(of: image), text: nil, time: elapsed())
    }

    // MARK: Steps

    private func screenshot(bundleID: String?, title: String?, isAutomatic: Bool) async throws -> Data? {
        let windows = try await capture.windows()
        guard let target = MeetingWindowPicker.target(
            in: windows, bundleID: bundleID, title: title, isAutomatic: isAutomatic, display: tools.display
        ) else { return nil }
        let image = try await capture.screenshot(target, showsCursor: false)
        guard !image.isEmpty else { throw MeetingError.emptyScreenshot }
        return image
    }

    private func hash(of image: Data) -> PerceptualHash? {
        tools.thumbnail(image, PerceptualHash.width, PerceptualHash.height).flatMap(PerceptualHash.init(pixels:))
    }

    /// An image without text is still worth keeping, so a failure here is not an error.
    private func recognize(_ image: Data) async -> String {
        ((try? await capture.recognizeText(in: image)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save(_ image: Data, hash: PerceptualHash?, text: String?, time: TimeInterval) async throws -> MeetingShot {
        let recognized: String
        if let text { recognized = text } else { recognized = await recognize(image) }
        let folder = try meetings.folder(for: meetingID)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let id = UUID()
        let stamp = TranscriptFormatter.timestamp(time).replacing(":", with: "-")
        let shot = MeetingShot(id: id, fileName: "\(stamp)-\(id.uuidString.prefix(8)).png", time: time, recognizedText: recognized)
        let file = folder.appending(path: shot.fileName)
        try image.write(to: file, options: .atomic)
        do {
            try await meetings.save(shot, in: meetingID)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        savedHash = hash ?? savedHash
        savedText = recognized
        return shot
    }

    /// Ignores times of day: meeting apps show a running clock.
    static func saysTheSame(_ first: String, _ second: String) -> Bool {
        let time = /\d{1,2}:\d{2}(?::\d{2})?(?:\s?[APap][Mm])?/
        let a = ContentWords(first.replacing(time, with: " ")), b = ContentWords(second.replacing(time, with: " "))
        if a.isEmpty, b.isEmpty { return true }
        return a.numbers == b.numbers && a.similarity(to: b) >= 0.9
    }
}
