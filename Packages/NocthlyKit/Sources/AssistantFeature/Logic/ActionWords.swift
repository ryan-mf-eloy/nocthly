import Foundation
import NocthlyCore

/// What a tool does, in the words a person would use. Told by its name, which servers write in English.
nonisolated enum ActionVerb: CaseIterable, Sendable {
    case send, reply, comment, create, update, save, delete, archive, move, schedule, share, publish, approve, review, assign, close, reopen, merge, run
    case search, read

    private var words: Set<String> {
        switch self {
        case .send: ["send", "post"]
        case .reply: ["reply", "respond"]
        case .comment: ["comment"]
        case .create: ["create", "add", "insert", "new"]
        case .update: ["update", "edit", "modify", "patch", "set", "change", "rename", "transition", "label", "unlabel"]
        case .save: ["save", "write"]
        case .delete: ["delete", "remove", "trash", "erase", "destroy"]
        case .archive: ["archive"]
        case .move: ["move"]
        case .schedule: ["schedule"]
        case .share: ["share", "invite"]
        case .publish: ["publish", "upload", "deploy"]
        case .approve: ["approve"]
        case .review: ["review"]
        case .assign: ["assign"]
        case .close: ["close", "complete", "resolve"]
        case .reopen: ["reopen", "uncomplete"]
        case .merge: ["merge"]
        case .run: ["run", "rerun", "execute", "trigger"]
        case .search: ["search", "find", "query", "lookup"]
        case .read: ["read", "get", "fetch", "list", "view", "retrieve", "show", "events", "current", "capture"]
        }
    }

    /// The first word of the name that says what it does.
    init?(toolName: String) {
        for word in Self.words(of: toolName) {
            if let verb = Self.allCases.first(where: { $0.words.contains(word) }) {
                self = verb
                return
            }
        }
        return nil
    }

    /// For the button that lets it happen.
    var name: String {
        switch self {
        case .send: L("Enviar", "Send")
        case .reply: L("Responder", "Reply")
        case .comment: L("Comentar", "Comment")
        case .create: L("Criar", "Create")
        case .update: L("Atualizar", "Update")
        case .save: L("Salvar", "Save")
        case .delete: L("Apagar", "Delete")
        case .archive: L("Arquivar", "Archive")
        case .move: L("Mover", "Move")
        case .schedule: L("Agendar", "Schedule")
        case .share: L("Compartilhar", "Share")
        case .publish: L("Publicar", "Publish")
        case .approve: L("Aprovar", "Approve")
        case .review: L("Revisar", "Review")
        case .assign: L("Atribuir", "Assign")
        case .close: L("Concluir", "Close")
        case .reopen: L("Reabrir", "Reopen")
        case .merge: L("Mesclar", "Merge")
        case .run: L("Executar", "Run")
        case .search: L("Buscar", "Search")
        case .read: L("Ler", "Read")
        }
    }

    /// Goes to someone or somewhere, which is then the thing to know.
    var hasTarget: Bool { [.send, .reply, .comment].contains(self) }

    /// "chat_postMessage" → chat, post, message.
    private static func words(of name: String) -> [String] {
        var words = [""]
        var previous: Character = " "
        for character in name {
            if !character.isLetter || (character.isUppercase && previous.isLowercase) { words.append("") }
            if character.isLetter { words[words.count - 1].append(contentsOf: character.lowercased()) }
            previous = character
        }
        return words.filter { !$0.isEmpty }
    }
}

nonisolated enum ActionText {
    /// "Enviar mensagem no Slack", and with which account when there is more than one: the mark of a service goes with its
    /// name. What Nocthly does itself needs none.
    static func name(of tool: ToolActivity) -> String {
        guard ToolText.nativeTitle(of: tool.name) == nil else { return tool.title }
        return [name(of: tool.title, in: tool.service.name), tool.service.account].compactMap(\.self).joined(separator: " · ")
    }

    static func name(of action: String, in service: String) -> String {
        guard !service.isEmpty, !action.localizedCaseInsensitiveContains(service) else { return action }
        return L("\(action) no \(service)", "\(action) in \(service)")
    }

    /// "Lendo o Linear", while it happens.
    static func progress(of tool: ToolActivity) -> String {
        if tool.state == .waiting { return L("Esperando você", "Waiting for you") }
        switch tool.name {
        case "notes_search": return L("Buscando nas notas", "Searching your notes")
        case "notes_read": return L("Lendo a nota", "Reading the note")
        case "notes_create": return L("Criando a nota", "Creating the note")
        case "notes_update": return L("Editando a nota", "Editing the note")
        case "meetings_search": return L("Buscando nas reuniões", "Searching your meetings")
        case "meeting_current": return L("Lendo a reunião", "Reading the meeting")
        case "calendar_events": return L("Vendo a agenda", "Looking at your calendar")
        case "event_create": return L("Criando o evento", "Creating the event")
        case "reminder_create": return L("Criando o lembrete", "Creating the reminder")
        case "screen_capture": return L("Olhando a tela", "Looking at the screen")
        case "knowledge_search": return L("Buscando nos seus arquivos", "Searching your files")
        case "skill_read": return L("Seguindo uma skill sua", "Following one of your skills")
        case "memory_save": return L("Guardando na memória", "Keeping it in memory")
        case "memory_forget": return L("Esquecendo", "Forgetting")
        default: break
        }
        let service = tool.service.name
        return switch ActionVerb(toolName: tool.name) {
        case .search: L("Buscando no \(service)", "Searching \(service)")
        case .read: L("Lendo o \(service)", "Reading \(service)")
        case .send, .reply, .comment: L("Enviando pelo \(service)", "Sending with \(service)")
        case .create: L("Criando no \(service)", "Creating in \(service)")
        case .update, .save, .move, .approve, .review, .assign, .close, .reopen, .archive, .merge: L("Atualizando o \(service)", "Updating \(service)")
        case .delete: L("Apagando no \(service)", "Deleting in \(service)")
        case .schedule, .share, .publish, .run, nil: L("Usando o \(service)", "Using \(service)")
        }
    }
}

nonisolated enum ApprovalText {
    /// "Enviar em #lançamento?", "Apagar página no Notion?", or only "Criar nota?" for what stays in Nocthly.
    static func question(for request: ApprovalRequest) -> String {
        if let memory = MemoryText(request) { return memory.question }
        if let target = target(of: request), let verb = ActionVerb(toolName: request.tool.name) {
            return target.isPlace ? L("\(verb.name) em \(target.name)?", "\(verb.name) to \(target.name)?") : L("\(verb.name) para \(target.name)?", "\(verb.name) to \(target.name)?")
        }
        let action = request.tool.title.isEmpty ? ToolText.humanized(request.tool.name) : request.tool.title
        return (request.tool.origin == .native ? action : ActionText.name(of: action, in: request.destination)) + "?"
    }

    /// For the button that allows it. Whatever has to ask is more than a look, so a name that only speaks of reading
    /// is not repeated.
    static func verb(for request: ApprovalRequest) -> String {
        if let memory = MemoryText(request) { return memory.verb }
        return switch ActionVerb(toolName: request.tool.name) {
        case .read, .search, nil: L("Permitir", "Allow")
        case let verb?: verb.name
        }
    }

    /// Who or what receives it, and the argument that says so. Only what can be read whole in the question.
    static func target(of request: ApprovalRequest) -> (key: String, name: String, isPlace: Bool)? {
        guard ActionVerb(toolName: request.tool.name)?.hasTarget == true, let arguments = request.call.arguments.objectValue else { return nil }
        for (key, isPlace) in [("channel", true), ("channel_name", true), ("to", false), ("recipient", false), ("recipients", false)] {
            var value = arguments[key]
            if let list = value?.arrayValue { value = list.count == 1 ? list[0] : nil }
            guard let name = value?.stringValue, isReadable(name) else { continue }
            return (key, name, isPlace && !name.hasPrefix("@"))
        }
        return nil
    }

    /// What is left to list once the question and the drawing were read. Nothing that goes may be missing from the three.
    /// - Parameters:
    ///   - undrawn: what the drawing leaves out. `nil` when there is no drawing.
    ///   - noteTitle: of the note that `note(changedBy:)` found, in place of its number.
    static func fields(of request: ApprovalRequest, undrawn: [String]?, noteTitle: String? = nil) -> [ToolText.Field] {
        if let memory = MemoryText(request) { return memory.fields }
        let target = target(of: request)?.key, changesNote = note(changedBy: request) != nil
        return ToolText.fields(of: request.call.arguments, schema: request.tool.inputSchema).filter { field in
            guard let undrawn, !field.key.isEmpty else { return field.key != target }
            return undrawn.contains(field.key)
        }.map { field in
            guard changesNote else { return field }
            var field = field
            switch field.key {
            case "id":
                field.label = L("Nota", "Note")
                if let noteTitle, !noteTitle.isEmpty { field.value = ToolText.visible(noteTitle) }
            case "append": field.label = L("Põe no fim", "Adds at the end")
            // What is in the note goes away.
            case "body": field.label = L("Troca tudo por", "Replaces it all with")
            default: break
            }
            return field
        }
    }

    /// The note that an action changes. Only its number is in the arguments, which tells the person nothing.
    static func note(changedBy request: ApprovalRequest) -> UUID? {
        guard request.tool.origin == .native, request.tool.name == "notes_update" else { return nil }
        return request.call.arguments["id"]?.stringValue.flatMap(UUID.init(uuidString:))
    }

    /// Short, in one line, and not the number a service gives it, such as "C024BE91L".
    private static func isReadable(_ name: String) -> Bool {
        guard (2...36).contains(name.count), name.contains(where: \.isLetter) else { return false }
        // Line breaks, and marks that turn the text around or cannot be seen.
        guard !name.unicodeScalars.contains(where: { [.control, .format, .lineSeparator].contains($0.properties.generalCategory) }) else { return false }
        return name.wholeMatch(of: /[A-Z][A-Z0-9]{7,}/) == nil
    }
}
