import AVFoundation
import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import Observation

/// Reads and cuts videos. Replaced in tests and in the scenes, where there is no video.
struct RecordingMedia {
    var poster: @Sendable (URL) async throws -> CGImage = { try await VideoTrimmer().poster(for: $0) }
    var filmstrip: @Sendable (URL, Int) async throws -> [CGImage] = { try await VideoTrimmer().filmstrip(for: $0, count: $1, maximumSide: 160) }
    var trim: @Sendable (CaptureItem, ClosedRange<TimeInterval>, Bool, @escaping @Sendable (Double) -> Void) async throws -> CaptureItem = {
        try await VideoTrimmer().trim($0, to: $1, replacingOriginal: $2, progress: $3)
    }
    var makesPlayer = true
}

/// One recording: playing it and keeping only a part.
@Observable
final class RecordingDetailModel {
    nonisolated enum Phase: Hashable, Sendable {
        case loading
        case ready
        case failed(String)
    }

    private(set) var item: CaptureItem
    private(set) var phase: Phase = .loading
    private(set) var poster: CGImage?
    private(set) var frames: [CGImage] = []
    private(set) var trim: TrimSelection
    private(set) var position: TimeInterval = 0
    private(set) var isPlaying = false
    /// The poster covers the player until it has something to show.
    private(set) var hasPlayed = false
    /// 0 to 1 while a cut is being written.
    private(set) var progress: Double?
    var isConfirmingReplace = false
    var toast: NToastItem?

    /// A small picture to look at while the video is opened.
    let preview: CGImage?
    /// Goes back to the library.
    @ObservationIgnored var onClose: () -> Void = {}
    /// The same, with a cut saved.
    @ObservationIgnored var onDone: () -> Void = {}
    @ObservationIgnored private(set) var player: AVPlayer?
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var cutting: Task<Void, Never>?
    @ObservationIgnored private var isClosed = false
    private let services: AppServices
    private let notch: NotchModel
    private let media: RecordingMedia
    private let copier: CaptureCopier

    static let frameCount = 14

    init(
        item: CaptureItem, services: AppServices, notch: NotchModel, preview: CGImage? = nil, media: RecordingMedia = RecordingMedia(),
        copier: CaptureCopier? = nil
    ) {
        self.item = item
        self.preview = preview
        self.services = services
        self.notch = notch
        self.media = media
        self.copier = copier ?? CaptureCopier(system: services.system)
        trim = TrimSelection(duration: item.duration ?? 0)
    }

    // MARK: Loading

    func load() async {
        isClosed = false
        phase = .loading
        do {
            let poster = try await media.poster(item.fileURL)
            guard !Task.isCancelled else { return }
            self.poster = poster
            if media.makesPlayer {
                let player = AVPlayer(playerItem: AVPlayerItem(url: item.fileURL))
                player.actionAtItemEnd = .pause
                self.player = player
            }
            phase = .ready
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(CaptureText.message(for: CaptureStore.exists(item.fileURL) ? error : CaptureFileError.missing))
            return
        }
        // The strip is a help, not a condition: without it the handles still work.
        let frames = (try? await media.filmstrip(item.fileURL, Self.frameCount)) ?? []
        if !Task.isCancelled { self.frames = frames }
    }

    /// Lets go of the video when the screen goes away. A cut goes on: the panel closes with any click outside, and
    /// that is not an answer to "cancel?".
    func close() {
        isClosed = true
        pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    // MARK: Playing

    func togglePlayback() { isPlaying ? pause() : play() }

    func play() {
        guard phase == .ready, !isPlaying, let player else { return }
        if position >= trim.end - 0.05 || position < trim.start { seek(to: trim.start) }
        // It only runs while the video does.
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.advanced(to: time.seconds) }
        }
        isPlaying = true
        hasPlayed = true
        player.play()
    }

    func pause() {
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        guard isPlaying else { return }
        isPlaying = false
        player?.pause()
    }

    private func advanced(to time: TimeInterval) {
        guard isPlaying, time.isFinite else { return }
        position = min(time, trim.end)
        guard time >= trim.end - 0.01 else { return }
        pause()
        position = trim.end
    }

    /// - Parameter isPrecise: while the pointer moves, a frame nearby right now beats the exact one later.
    func seek(to time: TimeInterval, isPrecise: Bool = true) {
        position = trim.clamp(time)
        guard let player else { return }
        hasPlayed = true
        let slack = isPrecise ? CMTime.zero : CMTime(seconds: 0.15, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: slack, toleranceAfter: slack)
    }

    // MARK: Cutting

    func moveStart(to time: TimeInterval, isPrecise: Bool = false) {
        pause()
        trim.moveStart(to: time)
        seek(to: trim.start, isPrecise: isPrecise)
    }

    func moveEnd(to time: TimeInterval, isPrecise: Bool = false) {
        pause()
        trim.moveEnd(to: time)
        seek(to: trim.end, isPrecise: isPrecise)
    }

    func resetTrim() {
        trim.reset()
        seek(to: position)
    }

    var canSaveCut: Bool { phase == .ready && trim.canTrim && trim.isTrimmed && progress == nil }

    /// "Pronto": the kept part becomes a video of its own, and the person is back in the library.
    func finish() {
        guard progress == nil else { return }
        if canSaveCut { saveCut(replacing: false) } else { onClose() }
    }

    /// Writes the kept part as a new recording, or over this one.
    func saveCut(replacing: Bool) {
        guard canSaveCut else { return }
        pause()
        progress = 0
        let (item, range, media) = (item, trim.range, media)
        let report: @Sendable (Double) -> Void = { [weak self] value in
            Task { @MainActor in if self?.progress != nil { self?.progress = value } }
        }
        cutting = Task {
            do {
                let result = try await media.trim(item, range, replacing, report)
                await finished(result, replacing: replacing)
            } catch is CancellationError {
                progress = nil
            } catch {
                progress = nil
                if !Task.isCancelled { notCut(error) }
            }
        }
    }

    func cancelCut() {
        cutting?.cancel()
        progress = nil
    }

    private func finished(_ result: CaptureItem, replacing: Bool) async {
        progress = nil
        do { try await services.captures.save(result) } catch { return notCut(error) }
        if isClosed {
            notch.send(.show(CapturePeeks.cut(result)))
        } else if replacing {
            item = result
            trim = TrimSelection(duration: result.duration ?? trim.length)
            position = 0
            frames = []
            hasPlayed = false
            player = nil
            await load()
            toast = NToastItem(L("Vídeo substituído", "Video replaced"), symbol: "checkmark")
        } else {
            onDone()
        }
    }

    private func notCut(_ error: any Error) {
        if isClosed { notch.send(.show(CapturePeeks.notCut(error))) } else { fail(error) }
    }

    // MARK: Other actions

    func copy() async {
        do {
            try await copier.copy(item)
            toast = NToastItem(L("Vídeo copiado", "Video copied"), symbol: "checkmark")
        } catch { fail(error) }
    }

    func fileToDrag() -> URL? { CaptureStore.exists(item.fileURL) ? item.fileURL : nil }
    func reveal() { services.system.revealInFinder(item.fileURL) }
    func openOutside() { services.system.open(item.fileURL) }

    private func fail(_ error: any Error) {
        toast = NToastItem(CaptureText.message(for: error), symbol: "exclamationmark.triangle", duration: 6)
    }
}
