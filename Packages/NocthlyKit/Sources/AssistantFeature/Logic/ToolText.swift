import Foundation
import NocthlyCore

/// Tool names and arguments in words a person reads.
nonisolated enum ToolText {
    struct Field: Hashable, Sendable {
        /// The argument. Empty when the arguments have no names.
        var key: String
        var label: String
        var value: String
    }

    static func nativeTitle(of name: String) -> String? {
        switch name {
        case "notes_search": L("Buscar notas", "Search notes")
        case "notes_read": L("Ler nota", "Read note")
        case "notes_create": L("Criar nota", "Create note")
        case "notes_update": L("Editar nota", "Edit note")
        case "meetings_search": L("Buscar reuniões", "Search meetings")
        case "meeting_current": L("Reunião atual", "Current meeting")
        case "calendar_events": L("Ver agenda", "See calendar")
        case "event_create": L("Criar evento", "Create event")
        case "reminder_create": L("Criar lembrete", "Create reminder")
        case "screen_capture": L("Ver a tela", "See the screen")
        case "knowledge_search": L("Buscar no conhecimento", "Search knowledge")
        case "skill_read": L("Usar skill", "Use skill")
        case "memory_save": L("Lembrar", "Remember")
        case "memory_forget": L("Esquecer", "Forget")
        default: nil
        }
    }

    /// "send_message", "sendMessage" and "send-message" become "Send message".
    static func humanized(_ name: String) -> String {
        var text = ""
        var previous: Character = " "
        for character in name {
            if "_-./".contains(character) {
                text.append(" ")
            } else {
                if character.isUppercase, previous.isLowercase { text.append(" ") }
                text.append(character.isUppercase && previous.isLowercase ? Character(character.lowercased()) : character)
            }
            previous = character
        }
        let words = text.split(separator: " ").joined(separator: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// In a single line.
    static func mainValue(of arguments: JSONValue) -> String? {
        guard let object = arguments.objectValue else { return nil }
        let preferred = ["query", "q", "search", "title", "name", "subject", "question", "text", "message", "content", "url", "path", "channel", "to"]
        let keys = preferred + object.keys.sorted()
        for key in keys {
            guard let text = object[key]?.stringValue else { continue }
            let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !line.isEmpty { return day(line) ?? String(line.prefix(160)) }
        }
        return nil
    }

    /// "2027-01-15" is how programs write "15 de jan.".
    private static func day(_ text: String) -> String? {
        guard text.wholeMatch(of: /\d{4}-\d{2}-\d{2}(T[\d:.]+(Z|[+-][\d:]+)?)?/) != nil,
              let date = try? Date(String(text.prefix(10)), strategy: Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
        else { return nil }
        return date.formatted(Date.FormatStyle(locale: AppLanguage.current.locale, timeZone: .gmt).day().month(.abbreviated))
    }

    /// Every argument, required ones first. Nothing is left out: the person decides from what they read here.
    static func fields(of arguments: JSONValue, schema: JSONValue = .null) -> [Field] {
        guard let object = arguments.objectValue else {
            return arguments.isNull ? [] : [Field(key: "", label: L("Conteúdo", "Content"), value: visible(text(of: arguments)))]
        }
        let required = schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let keys = required.filter { object[$0] != nil } + object.keys.sorted().filter { !required.contains($0) }
        return keys.compactMap { key in
            guard let value = object[key], !value.isNull else { return nil }
            let title = schema["properties"]?[key]?["title"]?.stringValue
            return Field(key: key, label: label(of: key) ?? title ?? humanized(key), value: visible(text(of: value)))
        }
    }

    /// Characters that nobody sees could carry a message, or turn the order of the others around. Each one becomes a mark
    /// that shows there is something.
    static func visible(_ text: String) -> String {
        text.reduce(into: "") { result, character in
            let isEmoji = character.unicodeScalars.first?.properties.isEmoji == true
            for scalar in character.unicodeScalars {
                result.unicodeScalars.append(isHidden(scalar) && !(isEmoji && "\u{200D}\u{FE0F}".unicodeScalars.contains(scalar)) ? "\u{FFFD}" : scalar)
            }
        }
    }

    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        if "\n\r\t".unicodeScalars.contains(scalar) { return false }
        return [.control, .format, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator].contains(scalar.properties.generalCategory)
            || scalar.properties.isDefaultIgnorableCodePoint
    }

    private static func label(of key: String) -> String? {
        switch key.lowercased() {
        case "channel", "channel_id", "channelid": L("Canal", "Channel")
        case "text", "message": L("Mensagem", "Message")
        case "body", "content", "markdown": L("Conteúdo", "Content")
        case "title", "name": L("Título", "Title")
        case "subject": L("Assunto", "Subject")
        case "to", "recipients": L("Para", "To")
        case "cc": "Cc"
        case "query", "q": L("Busca", "Search")
        case "url": L("Endereço", "Address")
        case "description": L("Descrição", "Description")
        case "due", "due_date", "duedate": L("Prazo", "Due")
        case "date": L("Data", "Date")
        case "start", "start_time": L("Início", "Start")
        case "end", "end_time": L("Fim", "End")
        case "amount": L("Valor", "Amount")
        case "notes": L("Notas", "Notes")
        case "replaces": L("No lugar de", "In place of")
        case "everywhere": L("Vale para tudo", "For everything")
        case "private": L("Íntimo", "Private")
        default: nil
        }
    }

    private static func text(of value: JSONValue) -> String {
        switch value {
        case .string(let text): return text.isEmpty ? L("(vazio)", "(empty)") : text
        case .bool(let flag): return flag ? L("Sim", "Yes") : L("Não", "No")
        case .array(let items) where items.allSatisfy({ $0.arrayValue == nil && $0.objectValue == nil }):
            return items.isEmpty ? L("(vazio)", "(empty)") : items.map(text(of:)).joined(separator: ", ")
        case .null, .int, .double: return value.jsonString
        case .array, .object: return value.prettyString
        }
    }
}
