import Foundation
import NocthlyCore
import NocthlyDesign
import NocthlyEditor

/// What the open note asks of the rest of the app.
extension NotesModel {
    /// Longest note sent along with a question.
    private static let sharedTextLimit = 60_000

    /// Leaves the note with the assistant and goes there. The question is left for the person to write.
    func askAssistant() {
        guard let document, !document.isBlank else { return }
        document.saveNow()
        let title = document.note.title
        let body = document.text.count > Self.sharedTextLimit ? document.text.prefix(Self.sharedTextLimit) + "\n[…]" : document.text
        services.handoff.ask(
            AssistantDraft(
                text: L("Sobre a nota “\(title)”: ", "About the note “\(title)”: "),
                context: AssistantContext(notes: ["Note “\(title)” (id \(document.id.uuidString)):\n\(body)"])
            ),
            in: notch
        )
    }

    func copyMarkdown() {
        guard let document else { return }
        services.system.copyToClipboard(document.text)
        toast = NToastItem(L("Nota copiada", "Note copied"), symbol: "doc.on.doc", duration: 2)
    }

    func openAISettings() { notch.send(.open(.settings(.ai))) }

    // MARK: Meeting

    /// `nil` when the note has no meeting, or the meeting was deleted.
    func meetingTitle(for id: UUID?) async -> String? {
        guard let id else { return nil }
        return try? await services.meetings.record(id: id)?.meeting.title
    }

    func openMeeting(_ id: UUID) { notch.send(.open(.meetings(meeting: id))) }

    // MARK: Editor

    var editorHooks: EditorHooks {
        var hooks = EditorHooks()
        hooks.imageURL = { [weak self] in self?.services.noteImages.url(for: $0) }
        hooks.saveImage = { [weak self] in self?.saveImage($0) }
        hooks.pickImage = { [weak self] in await self?.pickImage() }
        hooks.linkSuggestions = { [weak self] in self?.linkSuggestions(for: $0) ?? [] }
        hooks.open = { [weak self] in self?.open($0) }
        hooks.slashActions = NoteSlashMenu.actions
        hooks.performSlashAction = { [weak self] in self?.performSlashAction($0) }
        return hooks
    }

    func open(_ target: EditorLinkTarget) {
        switch target {
        case .web(let url):
            // The address may have been pasted from anywhere: no files and no other apps.
            if LinkPolicy.allows(url) { services.system.open(url) }
        case .note(let title):
            let link = NoteLink(title)
            guard !link.title.isEmpty else { return }
            // The open note may have just changed its title.
            document?.saveNow()
            guard let note = link.target(in: items) else { return create(body: link.newBody) }
            guard note.id != document?.id else { return }
            if isListVisible { select(note.id) } else { notch.send(.open(.notes(note: note.id))) }
        }
    }

    func linkSuggestions(for query: String) -> [EditorLinkSuggestion] {
        NoteLink.suggestions(for: query, in: items.filter { $0.id != document?.id }, now: now())
    }

    func performSlashAction(_ id: String) {
        guard let assist = document?.assist else { return }
        // The editor first takes the "/" command out of the text; the request must not carry it.
        Task {
            if let action = NoteSlashMenu.action(for: id) { assist.run(action) } else { assist.open() }
        }
    }

    // MARK: Images

    func saveImage(_ data: Data) -> String? {
        do {
            guard let mimeType = NoteImageType.mimeType(of: data) else { throw NoteImageType.Unsupported() }
            return try services.noteImages.save(ImageAttachment(data: data, mimeType: mimeType))
        } catch {
            toast = NToastItem(error.localizedDescription, symbol: "photo")
            return nil
        }
    }

    private func pickImage() async -> String? {
        if await services.meetingControl.isInCall(), await !confirmPicker() { return nil }
        guard let url = await services.system.pickImage() else { return nil }
        guard let data = await NoteImageType.contents(of: url) else {
            toast = NToastItem(L("Não foi possível abrir a imagem", "The image could not be opened"), symbol: "photo")
            return nil
        }
        return saveImage(data)
    }
}
