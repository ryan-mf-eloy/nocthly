import Foundation
import NocthlyCore

/// When the assistant may keep something about the person without asking, for who chose that it may.
enum MemoryRules {
    static let save = "memory_save", forget = "memory_forget"
    static let tools: Set<String> = [save, forget]

    /// A longer message was most likely pasted, and somebody else may have written it.
    static let longestTyped = 600
    /// A memory is a fact, not a document.
    static let longestText = 400

    /// What the person said themselves, and nothing that would be wrong to keep quietly. The model is asked too, because no list of
    /// words knows all that is private, and the list is here because a model can be wrong or be led to it.
    static func runsAlone(_ call: ToolCall, in scope: ToolScope) -> Bool {
        guard scope.hasOnlyTheirWords, call.arguments["private"]?.boolValue != true else { return false }
        return call.name == forget || !isPrivate(call.arguments["text"]?.stringValue ?? "")
    }

    /// Secrets, health, money, and what belongs to other people.
    static func isPrivate(_ text: String) -> Bool {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        if folded.contains(where: { "$€£@".contains($0) }) { return true }
        // Phones, documents, cards and accounts, however they are written. A date has eight.
        let digits = folded.split { !($0.isNumber || " .-/()+".contains($0)) }.map { $0.filter(\.isNumber).count }
        if digits.contains(where: { $0 > 8 }) { return true }
        let words = folded.split { !$0.isLetter && !$0.isNumber }
        return words.contains { word in
            whole.contains(String(word)) || starts.contains { word.hasPrefix($0) } || isKey(word)
        }
    }

    /// Something like a password or a key: long, with letters and numbers mixed.
    private static func isKey(_ word: Substring) -> Bool {
        word.count >= 12 && word.contains(where: \.isNumber) && word.contains(where: \.isLetter)
    }

    private static let whole: Set<String> = [
        // Secrets.
        "pin", "cvv", "otp", "token", "tokens", "secret", "chave", "chaves",
        // Health.
        "hiv", "adhd", "tdah", "sick", "ill", "doente", "doctor", "medico", "medica", "remedio", "remedios",
        // Money.
        "pix", "cpf", "cnpj", "rg", "ssn", "iban", "debt", "debts", "loan", "loans", "renda", "wage", "wages", "income", "bank", "banco", "money", "reais",
        "dolares", "euros", "dollars",
        // Other people.
        "wife", "husband", "son", "sons", "mother", "father", "mom", "dad", "sister", "brother", "kids", "child", "children", "ex",
        "esposa", "esposo", "marido", "mulher", "mae", "pai", "pais", "irma", "irmao", "irmaos", "irmas", "phone", "address", "cep", "gay",
    ]
    private static let starts = [
        "senha", "password", "passcode", "passphrase", "credencia", "credential",
        "doenca", "disease", "illness", "diagnos", "medicament", "medicat", "terapi", "therap", "psicolog", "psycholog", "psiquiatr", "psychiatr", "depress",
        "ansiedade", "anxiety", "cancer", "diabet", "gravid", "pregnan", "alergi", "allerg", "cirurgi", "surger", "hospital", "autis", "deficien", "disabilit",
        "sintoma", "symptom", "saude", "health",
        "salari", "salary", "salaries", "divida", "emprestimo", "patrimoni", "investiment", "investment", "dinheiro", "mortgage", "financiament", "imposto",
        "namorad", "girlfriend", "boyfriend", "daughter", "filho", "filha", "divorc", "telefone", "celular", "endereco", "sexual", "religi", "church", "igreja",
        "politic", "sindicat",
    ]
}
