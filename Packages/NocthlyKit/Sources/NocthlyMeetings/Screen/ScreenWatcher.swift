import Foundation
import NocthlyCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Looks at the meeting window from time to time and keeps an image of each thing that somebody else shares.
///
/// A look costs one small capture. The full image and its text are only taken when the small one settled, may be a
/// shared screen, and is new.
actor ScreenWatcher {
    struct Subject: Sendable {
        var bundleID: String?
        var title: String?
        /// Names that say nothing about what is on screen.
        var people: [String] = []
    }

    struct Look: Sendable {
        var snapshots: LiveMeeting.Snapshots
        var shot: MeetingShot?
    }

    struct Tuning: Hashable, Sendable {
        /// Below this the picture is the same: compression noise, a pointer, a blinking cursor.
        var same = 0.04
        /// Above this the picture is another one, whatever the text says.
        var different = 0.3
        /// In a shared screen, more than this is another slide. Less can be the camera of whoever presents, and reading
        /// the text to find out is not free, so not on every look.
        var clearlyMoved = 0.12
        var textCheckInterval: TimeInterval = 15
        /// Looks without a single different pixel, under other windows, until the app counts as not drawing.
        var frozenLooks = 3
        /// Times the text of one picture is read. A slide arrives blurred when the connection is slow, and its text only
        /// shows later.
        var mostChecks = 3
        init() {}
    }

    /// The previous look at a window.
    private struct Glimpse {
        var image: GreyImage
        var hash: PerceptualHash?
        /// When this picture was first seen.
        var since: TimeInterval
        var frozenLooks = 0
    }

    /// A picture that was already dealt with: kept, refused, or deleted by the person after being kept.
    private struct KnownPicture {
        var hash: PerceptualHash
        var hasStage: Bool
        var text = ""
        /// `nil` for an image the person asked for, which nobody judged.
        var verdict: ShareJudge.Verdict?
        var isKept: Bool
        var checks = 0
    }

    /// Wide enough to see lines of text, small enough to cost nothing.
    static let glanceWidth = 800

    private let meetingID: UUID
    private let capture: any CaptureService
    private let meetings: any MeetingsRepository
    private let tools: MeetingScreenTools
    private let tuning: Tuning

    private var glimpses: [UInt32: Glimpse] = [:]
    /// Where each window shows a shared screen right now.
    private var stages: [UInt32: PixelArea] = [:]
    private var known: [KnownPicture] = []
    private var lastTextCheck = -TimeInterval.infinity
    /// When a kept picture was last on screen. The next one appeared after that.
    private var lastKept: TimeInterval = 0
    private var hasSeenMeeting = false

    init(
        meetingID: UUID, capture: any CaptureService, meetings: any MeetingsRepository, tools: MeetingScreenTools, tuning: Tuning = Tuning()
    ) {
        self.meetingID = meetingID
        self.capture = capture
        self.meetings = meetings
        self.tools = tools
        self.tuning = tuning
    }

    // MARK: By itself

    /// Never two at a time. Throws when the window could not be seen; nothing is kept after a cancellation.
    func look(at subject: Subject, elapsed: @Sendable () -> TimeInterval) async throws -> Look {
        let windows: [MeetingWindowPicker.Candidate]
        switch MeetingWindowPicker.sight(in: await tools.windows(), bundleID: subject.bundleID, title: subject.title) {
        case .windows(let candidates): windows = candidates
        case .own: windows = []
        case .hidden:
            forget()
            return Look(snapshots: .paused)
        case .none:
            // Seen before and gone: another tab of the browser is in front of it.
            forget()
            return Look(snapshots: hasSeenMeeting ? .paused : .waiting)
        }
        hasSeenMeeting = hasSeenMeeting || windows.contains(where: \.isCertain)
        forget(except: windows.map(\.id))

        var best: Look?, failure: (any Error)?
        for window in windows {
            do {
                let look = try await look(at: window, people: subject.people, elapsed: elapsed)
                if look.snapshots == .taking || look.shot != nil { return look }
                if look.snapshots == .paused || best == nil { best = look }
            } catch {
                try Task.checkCancellation()
                failure = error
            }
        }
        if let failure, best == nil { throw failure }
        return best ?? Look(snapshots: .waiting)
    }

    private func look(at window: MeetingWindowPicker.Candidate, people: [String], elapsed: @Sendable () -> TimeInterval) async throws -> Look {
        let image = try await tools.glance(window.id, Self.glanceWidth)
        let now = elapsed()
        guard let previous = glimpses[window.id], previous.image.width == image.width, previous.image.height == image.height else {
            glimpses[window.id] = Glimpse(image: image, since: now)
            return state(of: window.id, isShared: stages[window.id] != nil)
        }
        let reading = WindowReading(image, previous: previous.image)
        let isSame = reading.isStill || previous.hash.map { $0.distance(to: reading.hash) < tuning.same } ?? false
        let isFrozen = window.isCovered && image == previous.image
        let glimpse = Glimpse(
            image: image, hash: reading.hash, since: isSame ? previous.since : now, frozenLooks: isFrozen ? previous.frozenLooks + 1 : 0
        )
        glimpses[window.id] = glimpse
        if glimpse.frozenLooks >= tuning.frozenLooks { return Look(snapshots: .paused) }

        let isSamePlace = reading.stage.flatMap { stage in stages[window.id].map { $0.isClose(to: stage, within: image.width / 50) } } ?? false
        // A video inside a shared screen is still a shared screen. Its frames are not worth keeping.
        guard reading.isStill || isSamePlace && reading.isAlmostStill else { return state(of: window.id, isShared: isSamePlace) }

        let closest = known.indices.filter { known[$0].hasStage == (reading.stage != nil) }
            .map { (index: $0, distance: known[$0].hash.distance(to: reading.hash)) }.min { $0.distance < $1.distance }
        let distance = closest?.distance ?? 1
        let seen = closest.flatMap { $0.distance < tuning.same ? $0.index : nil }
        if let seen, let verdict = known[seen].verdict, verdict == .shared || known[seen].checks >= tuning.mostChecks {
            return settle(verdict, window.id, reading, at: now)
        }
        guard ShareJudge.mayBeShared(reading, isShareWindow: window.isShare) else { return state(of: window.id, isShared: false) }
        let isNewSlide = isSamePlace && distance >= tuning.clearlyMoved
        guard isNewSlide || now - lastTextCheck >= tuning.textCheckInterval else { return state(of: window.id, isShared: isSamePlace) }

        guard let picture = try await picture(of: window.id, reading: reading, image: image) else {
            return state(of: window.id, isShared: isSamePlace)
        }
        lastTextCheck = now
        // Without the words nobody knows whose screen this is, so a failure here keeps nothing.
        let text = try await capture.recognizeText(in: picture.part)
        let windowText = reading.stage == nil ? text : try await capture.recognizeText(in: picture.window)
        try Task.checkCancellation()
        let verdict = ShareJudge.judge(reading, text: text, windowText: windowText, window: window, people: people)

        var entry = seen.map { known[$0] } ?? KnownPicture(hash: reading.hash, hasStage: reading.stage != nil, isKept: false)
        entry.verdict = verdict
        entry.checks += 1
        var shot: MeetingShot?
        if verdict == .shared, !entry.isKept {
            // The same words with a slightly different picture is somebody moving in their camera, not another slide.
            let twin = known.first {
                $0.verdict == .shared && $0.hash.distance(to: reading.hash) < tuning.different && Self.saysTheSame($0.text, text)
            }
            entry.text = twin?.text ?? text
            entry.isKept = true
            if twin == nil { shot = try await save(picture.part, text: text, time: max(glimpse.since, lastKept)) }
        }
        if let seen { known[seen] = entry } else { known.append(entry) }
        var look = settle(verdict, window.id, reading, at: now)
        look.shot = shot
        return look
    }

    /// Everything in the window and the part to keep. `nil` when it is no longer what was looked at.
    private func picture(of window: UInt32, reading: WindowReading, image: GreyImage) async throws -> (window: Data, part: Data)? {
        let full = try await capture.screenshot(.window(id: window), showsCursor: false)
        let area = reading.stage ?? PixelArea(all: image)
        guard !full.isEmpty, let small = tools.thumbnail(full, image.width, image.height) else { throw MeetingError.emptyScreenshot }
        guard PerceptualHash(small, area: area).distance(to: reading.hash) < tuning.clearlyMoved else { return nil }
        guard let stage = reading.stage else { return (full, full) }
        guard let part = tools.crop(full, stage.unit(of: image)) else { throw MeetingError.emptyScreenshot }
        return (full, part)
    }

    private func settle(_ verdict: ShareJudge.Verdict, _ window: UInt32, _ reading: WindowReading, at now: TimeInterval) -> Look {
        guard verdict == .shared else { return state(of: window, isShared: false) }
        stages[window] = reading.stage
        lastKept = max(lastKept, now)
        return Look(snapshots: .taking)
    }

    private func state(of window: UInt32, isShared: Bool) -> Look {
        if !isShared { stages[window] = nil }
        return Look(snapshots: isShared ? .taking : .waiting)
    }

    private func forget(except windows: [UInt32] = []) {
        glimpses = glimpses.filter { windows.contains($0.key) }
        stages = stages.filter { windows.contains($0.key) }
    }

    // MARK: On request

    /// Saves an image because the person asked for it.
    func captureNow(_ subject: Subject, elapsed: @Sendable () -> TimeInterval) async throws -> MeetingShot {
        guard let target = MeetingWindowPicker.target(
            in: await tools.windows(), bundleID: subject.bundleID, title: subject.title, display: tools.display
        ) else { throw MeetingError.windowNotFound }
        let image = try await capture.screenshot(target, showsCursor: false)
        guard !image.isEmpty else { throw MeetingError.emptyScreenshot }
        let time = elapsed()
        // An image without text is still what was asked for.
        let text = (try? await capture.recognizeText(in: image)) ?? ""
        let shot = try await save(image, text: text, time: time)
        if case .window(let id) = target, let size = glimpses[id]?.image, let small = tools.thumbnail(image, size.width, size.height) {
            let stage = StageFinder.find(in: small)
            known.append(KnownPicture(hash: PerceptualHash(small, area: stage ?? PixelArea(all: small)), hasStage: stage != nil, isKept: true))
        }
        return shot
    }

    // MARK: Saving

    private func save(_ image: Data, text: String, time: TimeInterval) async throws -> MeetingShot {
        let folder = try meetings.folder(for: meetingID)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let id = UUID()
        let stamp = TranscriptFormatter.timestamp(time).replacing(":", with: "-")
        let shot = MeetingShot(
            id: id, fileName: "\(stamp)-\(id.uuidString.prefix(8)).png", time: time,
            recognizedText: text.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let file = folder.appending(path: shot.fileName)
        try image.write(to: file, options: .atomic)
        do {
            try await meetings.save(shot, in: meetingID)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        return shot
    }

    /// Ignores times of day: many screens show a running clock.
    static func saysTheSame(_ first: String, _ second: String) -> Bool {
        let time = /\d{1,2}:\d{2}(?::\d{2})?(?:\s?[APap][Mm])?/
        let a = ContentWords(first.replacing(time, with: " ")), b = ContentWords(second.replacing(time, with: " "))
        if a.isEmpty, b.isEmpty { return true }
        return a.numbers == b.numbers && a.similarity(to: b) >= 0.9
    }
}

extension PixelArea {
    /// The same area in 0…1.
    func unit(of image: GreyImage) -> CGRect {
        let (width, height) = (Double(image.width), Double(image.height))
        return CGRect(x: Double(x) / width, y: Double(y) / height, width: Double(self.width) / width, height: Double(self.height) / height)
    }
}
