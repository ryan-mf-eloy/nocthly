import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDesign

/// Ways out of the editor. All of them render the document over the untouched image, off the main thread.
extension AnnotationEditorModel {
    /// The finished image and what is in it. Fails only if the system cannot make it.
    private func finished() async throws -> (image: CapturedImage, document: AnnotationDocument) {
        commitPending()
        guard let renderer else { throw CaptureError.unreadableImage }
        // The person may go on drawing while the image is made, and that is not in it.
        let document = document
        return (try await EditorOutput.image(document, with: renderer), document)
    }

    private func attempt(_ work: Work, _ body: () async throws -> Void) async {
        guard phase == .ready, self.work == nil else { return }
        self.work = work
        defer { self.work = nil }
        do { try await body() } catch { fail(error) }
    }

    func fail(_ error: any Error) {
        guard !isAway else { return notch.send(.show(CapturePeeks.notFinished(error))) }
        toast = NToastItem(CaptureText.message(for: error), symbol: "exclamationmark.triangle", duration: 6)
    }

    // MARK: Copy and save

    /// "Pronto": the image is on the clipboard, the changes are in the file, and the person is back where they were.
    func finish() async {
        var isDone = false
        await attempt(.finishing) {
            let (image, document) = try await finished()
            if EditorContent(document) != onDisk { try await write(image, of: document) }
            try await copier.copy(image, of: item.id)
            isDone = true
        }
        guard isDone else { return }
        if isAway { notch.send(.show(CapturePeeks.edited(item))) } else { onDone() }
    }

    func copy() async {
        await attempt(.copying) {
            try await copier.copy(finished().image, of: item.id)
            toast = NToastItem(L("Copiada", "Copied"), symbol: "checkmark")
        }
    }

    /// Saves and goes on editing. The editor keeps the original, so everything can still be undone and saved again.
    func save() async {
        commitPending()
        guard differsFromFile else { return }
        await attempt(.saving) {
            let (image, document) = try await finished()
            try await write(image, of: document)
            // Otherwise pasting would still give away what a blur has just hidden.
            if copier.isOnClipboard(item.id) { try await copier.copy(image, of: item.id) }
            toast = NToastItem(L("Salva", "Saved"), symbol: "checkmark")
        }
    }

    /// Replaces the file.
    private func write(_ image: CapturedImage, of document: AnnotationDocument) async throws {
        try await EditorOutput.write(image, over: item.fileURL)
        item.pixelWidth = image.pixelSize.width
        item.pixelHeight = image.pixelSize.height
        // The old text may be exactly what a blur has just hidden.
        item.recognizedText = ""
        fileChanged(to: document)
        try await services.captures.save(item)
        readText(of: image, for: item)
    }

    /// Writes a new file and leaves this one as it was.
    func saveCopy() async {
        await attempt(.saving) {
            let (image, document) = try await finished()
            let saved = try await CaptureStore.save(image, settings: settings.settings.capture, files: files)
            let copy = saved.item
            try await services.captures.save(copy)
            // The work is safe in the copy, so leaving keeps no draft.
            madeSafe(EditorContent(document))
            let system = services.system
            toast = NToastItem(
                saved.isElsewhere ? CapturePeeks.savedElsewhere(copy).title : L("Cópia salva", "Copy saved"), symbol: "checkmark",
                actionTitle: L("Mostrar", "Show"), duration: 6
            ) { system.revealInFinder(copy.fileURL) }
            readText(of: image, for: copy)
        }
    }

    /// Keeps the capture findable by its words.
    private func readText(of image: CapturedImage, for item: CaptureItem) {
        let services = services
        textTask?.cancel()
        textTask = Task(priority: .utility) { [weak self] in
            guard let png = try? await CaptureStore.png(image), !Task.isCancelled,
                  let text = try? await services.capture.recognizeText(in: png), !Task.isCancelled,
                  var current = try? await services.captures.captures(limit: .max).first(where: { $0.id == item.id }),
                  current.recognizedText != text
            else { return }
            current.recognizedText = text
            try? await services.captures.save(current)
            if let self, self.item.id == item.id { self.item.recognizedText = text }
        }
    }

    // MARK: Other places

    func askAssistant() async {
        await attempt(.sending) {
            let attachment = try await EditorOutput.attachment(finished().image)
            keepDraft()
            services.handoff.ask(AssistantDraft(context: AssistantContext(images: [attachment])), in: notch)
        }
    }

    func loadRecentNotes() async {
        recentNotes = Array(((try? await services.notes.notes(in: services.projectDesk.current?.id)) ?? []).prefix(4))
    }

    /// - Parameter id: `nil` starts a new note.
    func attach(toNote id: UUID?) async {
        await attempt(.attaching) {
            let attachment = try await EditorOutput.attachment(finished().image, maximumSide: 2560)
            let images = services.noteImages
            let path = try await EditorOutput.store(attachment, in: images)
            let link = "![\(L("Captura", "Screenshot"))](\(path))"
            var note: Note
            if let id, let existing = try await services.notes.note(id: id) {
                note = existing
                let text = note.body.trimmingCharacters(in: .whitespacesAndNewlines)
                note.body = text.isEmpty ? link + "\n" : text + "\n\n" + link + "\n"
                note.updatedAt = Date()
            } else {
                note = Note(
                    body: "# \(L("Captura", "Screenshot")) \(CaptureText.moment(item.createdAt))\n\n\(link)\n", projectID: services.projectDesk.current?.id
                )
            }
            try await services.notes.save(note)
            let (saved, notch) = (note, notch)
            toast = NToastItem(
                id == nil ? L("Nota criada com a imagem", "Note created with the image") : L("Imagem anexada à nota", "Image added to the note"),
                symbol: "checkmark", actionTitle: L("Abrir nota", "Open note"), duration: 6
            ) { notch.send(.open(.notes(note: saved.id))) }
        }
    }

    // MARK: Text in the image

    /// Reads the finished image, so that hidden words stay hidden, and copies what it says.
    func readText() async {
        guard phase == .ready, text != .reading else { return }
        text = .reading
        do {
            let png = try await CaptureStore.png(finished().image)
            let words = try await services.capture.recognizeText(in: png).trimmingCharacters(in: .whitespacesAndNewlines)
            guard text == .reading else { return }
            guard !words.isEmpty else {
                text = nil
                toast = NToastItem(L("Nenhum texto na imagem", "No text in the image"), symbol: "text.viewfinder")
                return
            }
            services.system.copyToClipboard(words)
            text = .found(words)
        } catch {
            guard text == .reading else { return }
            text = nil
            fail(error)
        }
    }

    // MARK: Drag

    /// A file for another app: the capture itself when nothing changed, or a finished copy of it.
    func fileToDrag() async -> URL? {
        guard phase == .ready, let renderer else { return nil }
        let document = shownDocument
        let content = EditorContent(document)
        if content == onDisk { return CaptureStore.exists(item.fileURL) ? item.fileURL : nil }
        if let dragged, dragged.content == content, CaptureStore.exists(dragged.url) { return dragged.url }
        let name = item.fileURL.deletingPathExtension().lastPathComponent
        guard let url = try? await EditorOutput.temporaryFile(document, with: renderer, named: name) else { return nil }
        dragged = (content, url)
        return url
    }
}

nonisolated enum EditorOutput {
    @concurrent static func image(_ document: AnnotationDocument, with renderer: AnnotationRenderer) async throws -> CapturedImage {
        if document.isPristine { return renderer.base }
        return try renderer.image(for: document)
    }

    static func format(of url: URL) -> AppSettings.Capture.ImageFormat {
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg": .jpeg
        case "heic", "heif": .heic
        default: .png
        }
    }

    @concurrent static func write(_ image: CapturedImage, over url: URL) async throws {
        let data = try image.data(as: format(of: url))
        do { try data.write(to: url, options: .atomic) } catch { throw CaptureError.saveFailed(error.localizedDescription) }
    }

    @concurrent static func store(_ attachment: ImageAttachment, in images: any NoteImageStoring) async throws -> String {
        try images.save(attachment)
    }

    /// Small enough for a model or a note, and still readable.
    @concurrent static func attachment(_ image: CapturedImage, maximumSide: CGFloat = 2048) async throws -> ImageAttachment {
        let small = reduced(image, to: maximumSide)
        let png = try small.data(as: .png)
        guard png.count > 3_000_000, let jpeg = try? small.data(as: .jpeg, quality: 0.85), jpeg.count < png.count else {
            return ImageAttachment(data: png, mimeType: "image/png")
        }
        return ImageAttachment(data: jpeg, mimeType: "image/jpeg")
    }

    static func reducedSize(_ size: CGSize, to maximumSide: CGFloat) -> CGSize {
        let factor = min(1, maximumSide / max(size.width, size.height, 1))
        return CGSize(width: max(1, (size.width * factor).rounded()), height: max(1, (size.height * factor).rounded()))
    }

    private static func reduced(_ image: CapturedImage, to maximumSide: CGFloat) -> CapturedImage {
        let full = image.pixelSize.cgSize
        let size = reducedSize(full, to: maximumSide)
        guard size != full, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        context.interpolationQuality = .high
        context.draw(image.image, in: CGRect(origin: .zero, size: size))
        return context.makeImage().map { CapturedImage(image: $0, scale: max(1, image.scale * size.width / full.width)) } ?? image
    }

    /// In a folder of its own, so that the file keeps its name. Older ones are removed: by then the app that
    /// received them has its copy.
    @concurrent static func temporaryFile(
        _ document: AnnotationDocument, with renderer: AnnotationRenderer, named name: String
    ) async throws -> URL {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appending(path: "nocthly-drag-captures", directoryHint: .isDirectory)
        for old in (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            let created = (try? old.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if created.timeIntervalSinceNow < -3600 { try? manager.removeItem(at: old) }
        }
        let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(name).png", directoryHint: .notDirectory)
        try renderer.data(for: document, as: .png).write(to: url)
        return url
    }
}
