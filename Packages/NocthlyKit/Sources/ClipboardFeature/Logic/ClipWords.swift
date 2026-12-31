import Foundation
import NocthlyCore

/// The words around the clips, in the language of the interface.
nonisolated enum ClipWords {
    // MARK: Time

    static func time(_ date: Date) -> String { date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.current.locale)) }

    static func heading(_ group: ClipPlan.Group, now: Date, calendar: Calendar = .current) -> String {
        switch group {
        case .pinned: L("Fixados", "Pinned")
        case .day(let date): day(date, now: now, calendar: calendar)
        }
    }

    /// Below a heading with the day the hour is enough. A pinned one can be from any day.
    static func moment(of clip: Clip, now: Date, calendar: Calendar = .current) -> String {
        guard clip.isPinned, !calendar.isDate(clip.copiedAt, inSameDayAs: now) else { return time(clip.copiedAt) }
        return clip.copiedAt.formatted(style(year: !calendar.isDate(clip.copiedAt, equalTo: now, toGranularity: .year), isShort: true, calendar: calendar))
    }

    private static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return L("Hoje", "Today") }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: before) { return L("Ontem", "Yesterday") }
        let text = date.formatted(style(year: !calendar.isDate(date, equalTo: now, toGranularity: .year), isShort: false, calendar: calendar))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func style(year: Bool, isShort: Bool, calendar: Calendar) -> Date.FormatStyle {
        var style = Date.FormatStyle(locale: AppLanguage.current.locale, calendar: calendar, timeZone: calendar.timeZone).day().month(isShort ? .abbreviated : .wide)
        if !isShort { style = style.weekday(.wide) }
        return year ? style.year() : style
    }

    // MARK: Kinds

    static func plural(_ kind: Clip.Kind) -> String {
        switch kind {
        case .text: L("Textos", "Text")
        case .link: L("Links", "Links")
        case .image: L("Imagens", "Images")
        case .files: L("Arquivos", "Files")
        case .color: L("Cores", "Colors")
        }
    }

    static func symbol(_ kind: Clip.Kind) -> String {
        switch kind {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .files: "doc"
        case .color: "paintpalette"
        }
    }

    /// For VoiceOver, which sees no picture, no colour and no icon.
    static func description(of clip: Clip, face: ClipFace, preview: LinkPreview? = nil, now: Date) -> String {
        let what = switch face.look {
        case .text(let text, _): text
        case .code(let text, _): L("Código: \(text)", "Code: \(text)")
        case .link(let link, let title): L("Link: \(preview?.title ?? title), \(link.host)", "Link: \(preview?.title ?? title), \(link.host)")
        case .image: [L("Imagem", "Image"), size(of: clip)].compactMap(\.self).joined(separator: ", ")
        case .color: L("Cor \(clip.text)", "Color \(clip.text)")
        case .files(let files): files.map(\.lastPathComponent).formatted(.list(type: .and).locale(AppLanguage.current.locale))
        }
        let app = clip.source.map { L("do \($0.name)", "from \($0.name)") }
        return ([what, app, moment(of: clip, now: now)].compactMap(\.self) + (clip.isPinned ? [L("fixado", "pinned")] : [])).joined(separator: ", ")
    }

    static func size(of clip: Clip) -> String? {
        guard let width = clip.pixelWidth, let height = clip.pixelHeight else { return nil }
        return "\(width) × \(height)"
    }

    /// Only of a text one would not count at a glance.
    static func length(of text: String) -> String? {
        guard text.utf8.count > 200 else { return nil }
        let count = text.count.formatted(.number.locale(AppLanguage.current.locale))
        return L("\(count) caracteres", "\(count) characters")
    }

    static func bytes(_ count: Int) -> String { Int64(count).formatted(.byteCount(style: .file).locale(AppLanguage.current.locale)) }

    // MARK: What was left out

    /// What happened, and why. Never what it was.
    static func refusal(_ refusal: ClipRefusal) -> (what: String, why: String) {
        let app = refusal.appName
        return switch refusal.reason {
        case .concealed: (
            L("Uma senha não foi guardada", "A password was not saved"),
            app.map { L("O \($0) marcou como secreta", "\($0) marked it as secret") } ?? L("O app marcou como secreta", "The app marked it as secret")
        )
        case .passwordApp: (
            L("Uma senha não foi guardada", "A password was not saved"),
            app.map { L("Veio do \($0)", "It came from \($0)") } ?? L("Veio de um app de senhas", "It came from a password app")
        )
        // The field can be of an app in the background, which left it on. Then it is no password that was copied.
        case .passwordField: (
            L("Isto não foi guardado", "This was not saved"), L("Há um campo de senha ativo em algum app", "A password field is active in some app")
        )
        case .excludedApp: (
            L("Isto não foi guardado", "This was not saved"),
            app.map { L("O \($0) fica de fora", "\($0) is left out") } ?? L("O app fica de fora", "The app is left out")
        )
        case .privateKey: (L("Uma chave não foi guardada", "A key was not saved"), L("É uma chave privada", "It is a private key"))
        case .token: (L("Uma chave não foi guardada", "A key was not saved"), L("Dá acesso a um serviço", "It gives access to a service"))
        case .cardNumber: (L("Um número de cartão não foi guardado", "A card number was not saved"), L("É um número de cartão válido", "It is a valid card number"))
        case .looksLikePassword: (L("Isto não foi guardado", "This was not saved"), L("Parece uma senha", "It looks like a password"))
        // Password managers do it, and so do private windows, whatever was copied there.
        case .cleared: (
            L("Um item saiu daqui", "An item was taken out"),
            app.map { L("O \($0) apagou a cópia", "\($0) cleared the copy") } ?? L("O app apagou a cópia", "The app cleared the copy")
        )
        case .tooLarge: (L("Isto não foi guardado", "This was not saved"), L("É grande demais", "It is too large"))
        case .notWritten: (L("Isto não foi guardado", "This was not saved"), L("Não deu para gravar no disco", "It could not be written to the disk"))
        }
    }

    /// Only the guess about what a text looks like can be turned off, and only it can be wrong.
    static func canBeAllowed(_ reason: ClipRefusal.Reason) -> Bool {
        switch reason {
        case .privateKey, .token, .cardNumber, .looksLikePassword: true
        case .concealed, .passwordApp, .passwordField, .excludedApp, .cleared, .tooLarge, .notWritten: false
        }
    }

    /// The folder of a file as people say it: "~/Desktop".
    static func place(of file: URL) -> String {
        let folder = file.deletingLastPathComponent().path, home = FileManager.default.homeDirectoryForCurrentUser.path
        return folder == home || folder.hasPrefix(home + "/") ? "~" + folder.dropFirst(home.count) : folder
    }

    static func paused(until date: Date?) -> String {
        date.map { L("Pausado até \(time($0))", "Paused until \(time($0))") } ?? L("Pausado", "Paused")
    }
}

/// Finds the words of a search in what is shown, ignoring case and accents like the search itself.
nonisolated enum ClipSearch {
    static func words(in query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Where the words are, in order and without overlaps. A word counts from its beginning, as in the search.
    static func ranges(of words: [String], in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for word in words where !word.isEmpty {
            var start = text.startIndex
            while start < text.endIndex, let range = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex) {
                if range.lowerBound == text.startIndex || !text[text.index(before: range.lowerBound)].isWordPart || !text[range.lowerBound].isWordPart {
                    found.append(range)
                }
                start = range.upperBound > start ? range.upperBound : text.index(after: start)
            }
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { merged, range in
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
    }

    /// Longer than this and what was found is only said to be there.
    private static let reach = 20_000

    /// What a tile shows of a text while searching: its beginning, or the part with the first word found.
    static func excerpt(of text: String, sample: String, words: [String], isCode: Bool) -> String {
        guard !words.isEmpty, ranges(of: words, in: String(sample.prefix(90))).isEmpty else { return sample }
        let text = String(text.prefix(reach))
        guard let match = ranges(of: words, in: text).first else { return sample }
        let lead = text.index(match.lowerBound, offsetBy: -24, limitedBy: text.startIndex) ?? text.startIndex
        guard lead > text.startIndex else { return sample }
        // From the beginning of a word, or of the line when it is near.
        let before = text[lead..<match.lowerBound]
        let start = before.lastIndex(where: \.isNewline) ?? before.firstIndex(where: \.isWhitespace)
        return "…" + ClipFace.sample(of: String(text[(start.map { text.index(after: $0) } ?? lead)...]), isCode: isCode).text
    }
}

private nonisolated extension Character {
    var isWordPart: Bool { isLetter || isNumber }
}
