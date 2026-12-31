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
        handOff { L("Sobre a nota “\($0)”: ", "About the note “\($0)”: ") }
    }

    /// The assistant does the sending, so the person reads the request first and approves what the service receives.
    func send(to destination: NoteDestination) {
        let name = destination.name
        handOff { title in
            guard let account = destination.account else {
                return L("Envie a nota “\(title)” para o \(name).", "Send the note “\(title)” to \(name).")
            }
            return L("Envie a nota “\(title)” para o \(name), na conta \(account).", "Send the note “\(title)” to \(name), with the account \(account).")
        }
    }

    private func handOff(_ request: (_ title: String) -> String) {
        guard let document, !document.isBlank else { return }
        document.saveNow()
        let title = document.note.title
        let body = document.text.count > Self.sharedTextLimit ? document.text.prefix(Self.sharedTextLimit) + "\n[…]" : document.text
        let context = AssistantContext(
            notes: ["Note “\(title)” (id \(document.id.uuidString)):\n\(body)"], projectID: document.note.projectID ?? projectID
        )
        services.handoff.ask(AssistantDraft(text: request(title), context: context), in: notch)
    }

    func copyMarkdown() {
        guard let document else { return }
        services.system.copyToClipboard(document.text)
        toast = NToastItem(L("Nota copiada", "Note copied"), symbol: "doc.on.doc", duration: 2)
    }

    /// Looks for words in the open note. They have to be typed, and a click in a menu does not bring the keyboard.
    func find() {
        notch.write(in: notch.state.route)
        document?.controller.perform(.find)
    }

    func openAISettings() { notch.send(.open(.settings(.ai))) }
    func openFolderSettings() { notch.send(.open(.settings(.notes))) }

    // MARK: AI

    /// The face: what to do with the selected text, or with the whole note.
    func toggleAssist() {
        guard let assist = document?.assist else { return }
        if !assist.isOpen { openAssist() } else if !assist.isUnfinished { closeAssist() }
    }

    func openAssist() {
        asksFromText = document?.controller.isFocused ?? false
        document?.assist.open()
    }

    func closeAssist() {
        document?.assist.close()
        if notch.hasKeyboard { focus(.editor) }
    }

    func runAssist(_ action: NoteAIAction) {
        document?.assist.run(action)
        if asksFromText { focus(.editor) }
    }

    /// Once the request was typed, the keyboard goes back to where it was: to the text, or to the app in front.
    func submitRequest() {
        guard document?.assist.submit() == true else { return }
        if asksFromText { focus(.editor) } else { notch.returnKeyboard() }
    }

    /// Tab and Esc in the text.
    func answerAssist(accepts: Bool) {
        guard let assist = document?.assist else { return }
        if assist.stage == .writing { assist.interrupt() } else if accepts { assist.keep() } else { assist.undo() }
    }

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
        hooks.ask = { [weak self] in self?.openAssist() }
        hooks.answerMark = { [weak self] in self?.answerAssist(accepts: $0) }
        return hooks
    }

    func open(_ target: EditorLinkTarget) {
        switch target {
        case .web(let url):
            // The address may have been pasted from anywhere: no files and no other apps.
            if LinkPolicy.allows(url) { services.system.open(url) }
        case .note(let title): follow(NoteLink(title))
        }
    }

    func linkSuggestions(for query: String) -> [EditorLinkSuggestion] {
        NoteLink.suggestions(for: query, in: items.filter { $0.id != document?.id && isListed($0.note) }, now: now())
    }

    func performSlashAction(_ id: String) {
        guard let assist = document?.assist else { return }
        // The editor first takes the "/" command out of the text; the request must not carry it.
        Task {
            if let action = NoteSlashMenu.action(for: id) { assist.run(action) } else { openAssist() }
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
