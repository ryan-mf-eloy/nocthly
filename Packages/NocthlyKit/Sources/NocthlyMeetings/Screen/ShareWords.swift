import Foundation

/// What the text of a meeting window says about who is sharing. Meeting apps write it down, in the person's language.
struct ShareWords: Hashable, Sendable {
    /// "Marina is presenting".
    let saysSomebodyShares: Bool
    /// "You are presenting". What is on screen is then the person's own.
    let saysPersonShares: Bool
    /// The buttons of a call are there: leave, microphone, camera.
    let showsCallControls: Bool

    /// - Parameters:
    ///   - text: read in the whole window.
    ///   - inner: read in the part that may be a shared screen. What it says there about sharing and about buttons are the
    ///     words of a document or of a conversation, not of the app around it.
    init(_ text: String, outside inner: String = "") {
        func padded(_ text: String) -> String { " " + SpeechText.normalized(text) + " " }
        let all = padded(text), part = inner.isEmpty ? "" : padded(inner)
        func says(_ phrases: [String]) -> Bool { phrases.contains { all.occurrences(of: " \($0) ") > part.occurrences(of: " \($0) ") } }
        // Words alone would lose the brackets of "Marina (Presenting)".
        let raw = SpeechText.fold(text), rawPart = SpeechText.fold(inner)
        saysPersonShares = Self.own.contains { all.contains(" \($0) ") }
        saysSomebodyShares = !saysPersonShares
            && (says(Self.others) || Self.labels.contains { raw.occurrences(of: $0) > rawPart.occurrences(of: $0) })
        showsCallControls = Self.controls.count { says($0) } >= 2
    }

    private static let own = [
        "you are presenting", "you re presenting", "you are sharing", "you re sharing", "you are screen sharing", "you re screen sharing",
        "you presenting", "you presentation", "your presentation", "sharing this tab", "stop presenting", "stop sharing", "stop share",
        "sua apresentacao", "compartilhando esta guia", "voce esta apresentando", "voce esta compartilhando", "voce apresentando", "voce apresentacao", "interromper apresentacao",
        "parar apresentacao", "parar de apresentar", "interromper compartilhamento", "parar compartilhamento", "parar de compartilhar",
        "estas presentando", "estas compartiendo", "dejar de presentar", "dejar de compartir",
    ]

    private static let others = [
        "is presenting", "is sharing", "is screen sharing", "s screen", "request control", "request remote control",
        "esta apresentando", "esta compartilhando", "vendo a tela de", "visualizando a tela de", "solicitar controle", "pedir controle",
        "esta presentando", "esta compartiendo", "viendo la pantalla de", "solicitar control",
    ]

    private static let labels = [
        "(presenting)", "(presentation)", "(apresentando)", "(apresentacao)", "(presentando)", "(presentacion)",
    ]

    private static let controls = [
        ["leave", "leave call", "sair", "encerrar", "salir"], ["mic", "mute", "unmute", "microfone", "mudo", "microfono", "silenciar"],
        ["camera", "video", "stop video", "start video"], ["raise", "raise hand", "levantar", "levantar a mao"], ["react", "reagir", "reactions", "reacoes"],
    ]

    /// How many different words with a meaning a text has, without the names of the people and the buttons of a call.
    static func count(in text: String, people: [String]) -> Int {
        let words = ContentWords(text.replacing(/\d{1,2}:\d{2}(?::\d{2})?/, with: " "))
        let ignored = ContentWords((people + controls.joined()).joined(separator: " "))
        return words.stems.subtracting(ignored.stems).count + words.numbers.count
    }
}

extension String {
    fileprivate func occurrences(of phrase: String) -> Int { components(separatedBy: phrase).count - 1 }
}

/// Decides whether a window shows what somebody else shares. Mistakes go one way: an image that is missing costs
/// little, a picture of people nobody agreed to costs a lot.
enum ShareJudge {
    enum Verdict: Hashable, Sendable {
        case shared
        case nothing
        /// What is on screen is the person's own share.
        case own
    }

    /// Fewer words are a name, a room or a button.
    private static let fewestWords = 6
    /// The whole window also has the words around the shared screen.
    private static let fewestWordsWithoutStage = 14

    /// Worth reading the text for.
    static func mayBeShared(_ reading: WindowReading, isShareWindow: Bool) -> Bool {
        guard reading.ink >= 0.05 else { return false }
        guard let stage = reading.stage else { return true }
        // Taller than wide beside the people is the panel of messages. A phone is only believed with words that say so.
        return reading.looksDrawn || isShareWindow || stage.width >= stage.height
    }

    /// - Parameters:
    ///   - text: read inside the stage, or everything when its borders are not clear.
    ///   - windowText: read in the whole window.
    static func judge(
        _ reading: WindowReading, text: String, windowText: String, window: MeetingWindowPicker.Candidate, people: [String]
    ) -> Verdict {
        var words = ShareWords(windowText)
        if words.saysPersonShares { return .own }
        if !window.isCertain, !window.isShare {
            // The window of an app that has calls and also conversations. Only what is around the picture tells which it is.
            if reading.stage != nil { words = ShareWords(windowText, outside: text) }
            guard words.showsCallControls || reading.stage != nil && words.saysSomebodyShares else { return .nothing }
        }
        let isNamed = window.isShare || words.saysSomebodyShares
        let count = ShareWords.count(in: text, people: people)
        guard let stage = reading.stage else {
            return isNamed && reading.ink >= 0.1 && count >= fewestWordsWithoutStage ? .shared : .nothing
        }
        if isNamed { return reading.looksDrawn || count >= fewestWords ? .shared : .nothing }
        return reading.looksDrawn && count >= fewestWords && stage.width >= stage.height ? .shared : .nothing
    }
}
