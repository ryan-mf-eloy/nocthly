import Foundation
import NocthlyCore

/// The words for keeping something about the person, which is not an action like the others: what is asked is the sentence itself.
nonisolated struct MemoryText: Sendable {
    let question: String
    let verb: String
    /// Everything that goes, whole.
    let fields: [ToolText.Field]

    /// `nil` for any other action.
    init?(_ request: ApprovalRequest) {
        guard request.tool.origin == .native else { return nil }
        let arguments = request.call.arguments
        func value(_ key: String) -> String { ToolText.visible(arguments[key]?.stringValue ?? "") }
        switch request.tool.name {
        case "memory_save":
            let old = value("replaces")
            question = old.isEmpty ? L("Lembrar disto?", "Remember this?") : L("Corrigir o que eu lembro?", "Correct what I remember?")
            verb = L("Lembrar", "Remember")
            var fields = [ToolText.Field(key: "text", label: old.isEmpty ? "" : L("Agora", "Now"), value: value("text"))]
            if !old.isEmpty { fields.insert(ToolText.Field(key: "replaces", label: L("Antes", "Before"), value: old), at: 0) }
            // In a conversation of a project it would only count there.
            if arguments["everywhere"]?.boolValue == true {
                fields.append(ToolText.Field(key: "everywhere", label: L("Vale para", "Counts in"), value: L("Tudo", "Everything")))
            }
            self.fields = fields
        case "memory_forget":
            question = L("Esquecer isto?", "Forget this?")
            verb = L("Esquecer", "Forget")
            fields = [ToolText.Field(key: "text", label: "", value: value("text"))]
        default: return nil
        }
    }

    /// What "always" means here: the choice of the settings, with what it still asks about.
    static var always: (title: String, detail: String) {
        (L("Guardar sozinho daqui em diante", "Keep things by itself from now on"),
         L("Ainda pergunta do que vem de fora e do que é íntimo", "Still asks about what comes from outside or is private"))
    }

    /// "Guardado", for the line in the conversation.
    static func done(_ change: MemoryChange, _ state: MemoryChange.State) -> String {
        switch (state, change.before, change.after) {
        case (.undone, _, _): L("Desfeito", "Undone")
        case (_, nil, _): L("Guardado", "Kept")
        case (_, _, nil): L("Esquecido", "Forgotten")
        case (_, _, _): L("Corrigido", "Corrected")
        }
    }
}
