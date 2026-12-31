import AppKit
import ImageIO
import NocthlyCore
import Observation

/// Brings files and pictures into the composer: chosen, dropped or pasted, the screen or a window. It belongs to the session,
/// so a file that is on its way arrives with the panel closed too.
@Observable
final class Attacher {
    enum Problem: Equatable {
        case noPermission
        case tooMany
        case failed(String)
    }

    /// Files of one question.
    static let limit = 10

    private(set) var windows: [CapturableWindow] = []
    private(set) var isBusy = false
    var problem: Problem?
    /// The system's file window shows in screen sharing, so it asks first during a call.
    var confirmsPicker = false

    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let support: () -> FileSupport
    @ObservationIgnored private var work: [UUID: Task<Void, Never>] = [:]

    /// - Parameter support: what the model in use does with files.
    init(services: AppServices, support: @escaping () -> FileSupport) {
        self.services = services
        self.support = support
    }

    // MARK: Files

    var takesFiles: Bool { services.files != nil && services.attachments != nil }

    func chooseFiles(for thread: AssistantThread) async {
        if await services.meetingControl.isInCall() { confirmsPicker = true } else { await openPicker(for: thread) }
    }

    func openPicker(for thread: AssistantThread) async { add(await services.system.pickFiles(), to: thread) }

    /// They show at once by their names. While an answer is written they wait in the field, for the next question.
    func add(_ urls: [URL], to thread: AssistantThread) {
        guard let reader = services.files, let repository = services.attachments, !urls.isEmpty else { return }
        let room = max(Self.limit - thread.draft.files.count, 0)
        problem = urls.count > room ? .tooMany : nil
        for url in urls.prefix(room) {
            let entry = DraftFile(file: FileAttachment(name: url.lastPathComponent, kind: .document, mimeType: ""), state: .adding)
            thread.draft.files.append(entry)
            work[entry.id] = Task {
                await copy(url, as: entry.id, to: thread, reader, repository)
                prepare(thread)
            }
        }
    }

    private func copy(
        _ url: URL, as id: UUID, to thread: AssistantThread, _ reader: any FileReading, _ repository: any AttachmentsRepository
    ) async {
        defer { work[id] = nil }
        do {
            var file = try await reader.describe(url)
            file.id = id
            try await repository.add(file, from: url)
            guard !Task.isCancelled else { return try await repository.delete(id: id) }
            thread.update(id) { entry in
                entry.file = file
                entry.state = .ready
            }
        } catch {
            guard !Task.isCancelled else { return }
            let reason = (error as? FileReadingError)?.localizedDescription ?? L("Não deu para copiar", "It could not be copied")
            thread.update(id) { $0.state = .refused(reason) }
        }
    }

    func remove(_ file: UUID, from thread: AssistantThread) {
        stop([file])
        thread.removeFile(file)
        problem = nil
        // The one of a question that is being edited still belongs to it.
        guard !thread.mentions(file), let repository = services.attachments else { return }
        Task { try? await repository.delete(id: file) }
    }

    /// Nobody waits for these any more. A long recording would go on being heard with nothing on screen.
    func stop(_ files: some Sequence<UUID>) { for file in files { work.removeValue(forKey: file)?.cancel() } }

    /// Erasing the conversations takes the files of the questions that were not sent yet too.
    func dropErased(from thread: AssistantThread) async {
        guard let repository = services.attachments else { return }
        for entry in thread.draft.files {
            switch entry.state {
            // These never got into the folder.
            case .adding, .refused: continue
            case .ready, .reading, .unreadable: break
            }
            guard await repository.url(for: entry.id) == nil else { continue }
            stop([entry.id])
            thread.removeFile(entry.id)
        }
    }

    /// Reads now what the model in use does not open, so that the person knows before sending what it will not get. To be
    /// called again when another model is chosen.
    func prepare(_ thread: AssistantThread) {
        guard let reader = services.files, let repository = services.attachments else { return }
        let whole = support().whole(thread.draft.files.map(\.file))
        for entry in thread.draft.files {
            switch entry.state {
            case .unreadable where whole.contains(entry.id):
                thread.update(entry.id) { $0.state = .ready }
            case .ready where entry.length == nil && !whole.contains(entry.id):
                thread.update(entry.id) { $0.state = .reading }
                work[entry.id] = Task { await read(entry.file, for: thread, reader, repository) }
            case .adding, .ready, .reading, .unreadable, .refused:
                break
            }
        }
    }

    private func read(
        _ file: FileAttachment, for thread: AssistantThread, _ reader: any FileReading, _ repository: any AttachmentsRepository
    ) async {
        do {
            let content = try await repository.content(of: file, reading: reader)
            guard !Task.isCancelled else { return }
            thread.update(file.id) { entry in
                entry.length = content.text.count
                entry.isPartial = content.isPartial
                entry.state = .ready
            }
        } catch {
            guard !Task.isCancelled else { return }
            thread.update(file.id) { $0.state = .unreadable(error.localizedDescription) }
            // Another model may have been chosen meanwhile, one that opens it.
            prepare(thread)
        }
        work[file.id] = nil
    }

    // MARK: The screen

    /// Kept fresh ahead of the menu. Without the permission it stays quiet, because listing windows would ask for it.
    func refreshWindows() async {
        guard await services.permissions.status(of: .screenRecording) == .granted,
              let found = try? await services.capture.windows() else { return }
        windows = Array(found.filter { !$0.title.isEmpty }.prefix(8))
    }

    func capture(_ target: CaptureTarget, for thread: AssistantThread) async {
        var status = await services.permissions.status(of: .screenRecording)
        if status == .notDetermined { status = await services.permissions.request(.screenRecording) }
        guard status != .denied else {
            problem = .noPermission
            return
        }
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        problem = nil
        do {
            let picture = try await services.capture.screenshot(target, showsCursor: false)
            thread.draft.images.append(AttachedImage(ImageAttachment(data: picture, mimeType: "image/png")))
        } catch {
            problem = .failed(error.localizedDescription)
        }
    }

    func openPermission() async {
        problem = nil
        await services.permissions.openSettings(for: .screenRecording)
    }

    /// The screen under the pointer: the one with the panel, since the person has just clicked in it.
    static var currentDisplay: UInt32? {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        return (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

nonisolated enum ImageCodec {
    @concurrent
    static func thumbnail(of data: Data, pixels: Int) async -> NSImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { scaled($0, pixels: pixels) }
    }

    @concurrent
    static func thumbnail(of file: URL, pixels: Int) async -> NSImage? {
        CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { scaled($0, pixels: pixels) }
    }

    private static func scaled(_ source: CGImageSource, pixels: Int) -> NSImage? {
        let known = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        guard let width = known?[kCGImagePropertyPixelWidth] as? Int, let height = known?[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= FileContent.mostPixels / height else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            .map { NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height)) }
    }
}
