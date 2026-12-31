import Foundation

/// Whether an address opens a door by itself: a code, a token, a signature, an invitation, a file shared with "anyone who
/// has the link", or something that happens when it is opened, like leaving a list. Opening such a link can use it up,
/// confirm something or tell a site that somebody is there, so in doubt the answer is yes and the link stays as it was copied.
enum LinkSecrets {
    static func arePresent(in address: LinkAddress) -> Bool {
        let labels = address.host.split(separator: ".")
        if isDoor(address.host) || labels.first.map({ doors.contains($0) }) == true || labels.contains(where: { !$0.hasPrefix("xn--") && looksRandom($0) }) {
            return true
        }
        if PasswordApps.isPage("https://\(address.host)/") || SecretShape.reason(for: address.url.absoluteString) != nil { return true }
        guard let path = decoded(address.path), !isDoor(path: path, on: address.host) else { return true }
        return address.query.map { !areHarmless(parameters(in: $0), on: address) } ?? false || address.fragment.map { isDoor(fragment: $0, on: address) } ?? false
    }

    /// The part after "#" is never sent, and still says what the link is for. Most of the time it is a place in the page.
    private static func isDoor(fragment: String, on address: LinkAddress) -> Bool {
        // The words that a browser is to look for in the page come after this.
        guard let text = decoded(fragment.range(of: ":~:").map { fragment[..<$0.lowerBound] } ?? fragment[...]) else { return true }
        // "#/reset/…" is for the program in the page.
        if text.contains("/") { return isDoor(path: text, on: address.host) }
        return text.contains("=") ? !areHarmless(parameters(in: text), on: address) : isSecret(value: text)
    }

    // MARK: Sites

    /// Where links are for whoever has them, or for who signs in.
    private static let doorHosts: Set<String> = [
        // Files and documents
        "docs.google.com", "drive.google.com", "script.google.com", "forms.gle", "photos.google.com", "photos.app.goo.gl", "notebooklm.google.com",
        "dropbox.com", "dropboxusercontent.com", "db.tt", "box.com", "wetransfer.com", "we.tl", "mega.nz", "mega.io", "mega.co.nz", "mediafire.com",
        "sharepoint.com", "onedrive.com", "onedrive.live.com", "1drv.ms", "office.com", "icloud.com", "pcloud.link", "pcloud.com", "fromsmash.com",
        "swisstransfer.com", "gofile.io", "file.io", "send.vis.ee", "filemail.com", "transfernow.net", "egnyte.com", "sync.com",
        "notion.so", "app.notion.com", "atlassian.net", "airtable.com", "coda.io", "quip.com", "clickup.com", "monday.com", "basecamp.com",
        "docusign.net", "docusign.com", "clicksign.com", "pandadoc.com", "hellosign.com", "d4sign.com.br", "autentique.com.br", "zapsign.com.br",
        // Messages, mail and meetings
        "mail.google.com", "calendar.google.com", "calendar.app.google", "chat.google.com", "meet.google.com", "accounts.google.com",
        "outlook.com", "live.com", "teams.microsoft.com", "microsoftonline.com", "slack.com", "discord.gg", "discord.com", "chat.whatsapp.com",
        "wa.me", "api.whatsapp.com", "web.whatsapp.com", "signal.group", "signal.me", "zoom.us", "zoom.com", "webex.com", "whereby.com", "proton.me",
        // Secrets that open once
        "onetimesecret.com", "privnote.com", "password.link", "pwpush.com", "yopass.se", "scrt.link", "1ty.me",
        // A computer of somebody
        "ngrok.io", "ngrok.app", "ngrok.dev", "ngrok-free.app", "ngrok-free.dev", "trycloudflare.com", "loca.lt", "localhost.run", "ts.net", "serveo.net",
        "nip.io", "sslip.io", "xip.io", "localtest.me", "lvh.me",
    ]

    /// How the part of a site is called where people sign in, and through which the links of a message count who clicked.
    private static let doors: Set<Substring> = [
        "login", "signin", "auth", "oauth", "sso", "accounts", "account", "myaccount", "secure", "mail", "webmail", "email", "click", "clicks", "track",
        "tracking", "trk", "unsubscribe", "preferences", "invite", "vpn", "intranet", "admin", "conta", "minhaconta", "pay", "checkout", "invoice",
    ]

    private static func isDoor(_ host: String) -> Bool { doorHosts.contains { host == $0 || host.hasSuffix("." + $0) } }

    /// Below these, an odd name is only the name of something public.
    private static let open: [(host: String, folders: Set<String>)] = [
        ("github.com", ["blob", "tree", "commit", "commits", "pull", "issues", "releases", "compare", "wiki", "discussions"]),
        ("gitlab.com", ["blob", "tree", "commit", "commits", "merge_requests", "issues", "compare", "wikis"]),
        ("bitbucket.org", ["src", "commits", "pull-requests"]), ("codeberg.org", ["src", "commit", "issues", "pulls"]),
        ("wikipedia.org", ["wiki"]), ("open.spotify.com", ["track", "album", "playlist", "artist", "episode", "show"]),
    ]

    /// Their query is about who clicked and where, and is not sent.
    private static let pathSites = [
        "instagram.com", "threads.net", "threads.com", "tiktok.com", "x.com", "twitter.com", "linkedin.com", "reddit.com", "pinterest.com", "spotify.com",
        "medium.com", "substack.com", "airbnb.com", "airbnb.com.br", "booking.com", "mercadolivre.com.br", "mercadolibre.com", "aliexpress.com", "shopee.com.br",
        "magazineluiza.com.br", "amazon.com", "amazon.com.br", "amazon.co.uk", "amazon.de", "amazon.es", "amazon.fr", "amazon.it", "amazon.com.mx",
    ]

    static func saysAllInItsPath(_ address: LinkAddress) -> Bool {
        address.path.count > 1 && pathSites.contains { address.host == $0 || address.host.hasSuffix("." + $0) }
    }

    // MARK: Path

    /// What is done with a link and not read. Alone in its place in the path, or beside words that say of whom.
    private static let actions: Set<String> = [
        "login", "logon", "signin", "signup", "logout", "auth", "oauth", "oauth2", "authorize", "authenticate", "sso", "saml", "verify", "verification", "confirm",
        "confirmation", "validate", "validation", "activate", "activation", "unsubscribe", "unsub", "optout", "reset", "password", "passwd", "forgot", "recover",
        "recovery", "invite", "invites", "invitation", "invitations", "join", "joinchat", "magic", "token", "tokens", "otp", "onetime", "secret", "secrets",
        "callback", "session", "accept", "redeem", "claim", "approve", "authcode", "passwordless", "impersonate", "shared", "sharing",
        // Português
        "entrar", "acessar", "acesso", "autenticar", "autenticacao", "autorizar", "senha", "redefinir", "recuperar", "confirmar", "confirmacao", "verificar",
        "verificacao", "validar", "validacao", "ativar", "ativacao", "convite", "convites", "descadastrar", "descadastro", "desinscrever", "aceitar", "resgatar",
        // Español, français, Deutsch, italiano
        "contrasena", "restablecer", "activar", "invitacion", "connexion", "motdepasse", "verifier", "confirmer", "activer", "desabonner", "desinscription",
        "desinscrire", "anmelden", "passwort", "bestatigen", "bestaetigen", "abmelden", "einladung", "aktivieren", "accedi", "conferma", "verifica",
        "disiscriviti", "invito",
    ]

    private static let companions: Set<String> = [
        "email", "e", "mail", "account", "accounts", "user", "users", "link", "links", "url", "my", "me", "your", "now", "in", "on", "up", "out", "opt", "one", "time",
        "new", "change", "device", "address", "team", "friend", "request", "code", "a", "o", "de", "da", "do", "conta", "usuario", "inscricao", "cancelar",
        "cancel", "newsletter", "subscription", "list", "lista", "cadastro", "correo", "cuenta", "mot", "passe", "php", "aspx", "html", "jsp",
    ]

    private static func isDoor(path: String, on host: String) -> Bool {
        let segments = path.split(separator: "/")
        let folders = open.first { host == $0.host || host.hasSuffix("." + $0.host) }?.folders
        for segment in segments {
            if let folders, folders.contains(segment.lowercased()) { return false }
            // "/ref=sr_1_3" and "/page;jsessionid=…"
            let pieces = segment.split(separator: ";")
            for piece in pieces where piece.contains("=") {
                let (name, value) = halves(of: piece)
                if !isTracker(name), isSecret(name: name) || isSecret(value: value) { return true }
            }
            guard let first = pieces.first, !first.contains("=") else { continue }
            let words = words(in: String(first))
            let hasAction = words.contains(where: actions.contains)
            if hasAction, words.allSatisfy({ actions.contains($0) || companions.contains($0) }) { return true }
            if hasAction, first.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { looksRandom($0, from: 12) }) { return true }
            // "+" starts an invitation of Telegram.
            if isSecret(value: String(first)) || host == "t.me" && first.hasPrefix("+") { return true }
        }
        return false
    }

    // MARK: Query

    struct Parameter {
        var name: String
        var value: String
        /// As it was written.
        var source: String
    }

    static func parameters(in query: String) -> [Parameter] {
        query.split(whereSeparator: { $0 == "&" || $0 == ";" }).map { piece in
            let (name, value) = halves(of: piece)
            return Parameter(name: name, value: value, source: String(piece))
        }
    }

    private static func halves(of piece: Substring) -> (name: String, value: String) {
        let halves = piece.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        func plain(_ text: Substring) -> String { decoded(text.replacing("+", with: " ")) ?? String(text) }
        return (plain(halves[0]), halves.count > 1 ? plain(halves[1]) : "")
    }

    private static func areHarmless(_ parameters: [Parameter], on address: LinkAddress) -> Bool {
        let isYouTube = address.host == "youtube.com" || address.host.hasSuffix(".youtube.com"), isInPath = saysAllInItsPath(address)
        return parameters.allSatisfy { parameter in
            if isTracker(parameter.name) || isYouTube && ["v", "list"].contains(parameter.name) { return true }
            return !isSecret(name: parameter.name) && (isInPath || !isSecret(value: parameter.name) && !isSecret(value: parameter.value))
        }
    }

    private static let names: Set<String> = [
        "tok", "code", "codigo", "key", "chave", "sig", "sign", "signed", "assinatura", "hash", "hmac", "pass", "pwd", "pin", "otp", "totp", "auth", "authorization",
        "jwt", "saml", "samlrequest", "samlresponse", "relaystate", "ticket", "sid", "sess", "nonce", "challenge", "policy", "expires", "expire", "expiry", "exp",
        "expiration", "grant", "access", "acesso", "convite", "validate", "activate", "reset", "magic", "login", "signin", "optout", "email", "mail", "phone",
        "telefone", "celular", "cpf", "cnpj", "guest", "resourcekey", "rlkey", "tk", "hdnts", "hdnea", "hdntl", "amz", "goog", "awsaccesskeyid", "googleaccessid",
        "contrasena", "clave", "motdepasse", "passwort",
    ]

    /// Inside of a name written in one piece, as in "accesstoken".
    private static let stems = ["token", "secret", "passw", "passcode", "senha", "signature", "apikey", "authkey", "session", "credential", "unsub", "confirm", "verif", "invit", "recover", "oauth"]

    private static func isSecret(name: String) -> Bool {
        let whole = name.lowercased()
        return words(in: name).contains(where: names.contains) || names.contains(whole.filter { $0.isLetter || $0.isNumber }) || stems.contains(where: whole.contains)
    }

    private static let trackers: Set<String> = [
        "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "gad_source", "gad_campaignid", "msclkid", "yclid", "twclid", "ttclid", "igsh", "igshid", "si",
        "li_fat_id", "rcm", "trk", "mc_cid", "mc_eid", "mkt_tok", "_hsenc", "_hsmi", "__s", "vero_id", "vero_conv", "oly_enc_id", "oly_anon_id", "rb_clickid", "s_cid",
        "ref", "ref_", "ref_src", "ref_url", "referrer", "feature", "pp", "cmpid", "share_id", "tracking_id", "ved", "sxsrf", "ei", "gs_lp", "sca_esv", "srsltid", "spm", "scm",
        "linkcode", "linkid", "crid", "dib", "dib_tag", "qid", "sprefix", "smid", "wt_mc", "at_medium", "at_campaign", "ncid", "cid", "sfmc_id", "epik", "_ga", "_gl",
    ]

    /// Says where a link was clicked, and often by whom. The page is the same without it.
    static func isTracker(_ name: String) -> Bool {
        let name = name.lowercased()
        return trackers.contains(name) || ["utm_", "pd_rd_", "pf_rd_", "hsa_", "mtm_", "pk_"].contains(where: name.hasPrefix)
    }

    // MARK: Values

    private static func isSecret(value: String) -> Bool {
        guard value.utf8.count >= 6 else { return false }
        if value.contains("://") { return LinkAddress(page: value) == nil }
        return value.utf8.count > 300 || value.split(whereSeparator: \.isWhitespace).contains { PasswordWord.isAccount($0) } || looksRandom(value)
            || SecretShape.reason(for: value) != nil
    }

    /// Made by a machine and long enough to be a key, with nothing around it that reads as a title.
    static func looksRandom(_ text: some StringProtocol, from minimum: Int = 16) -> Bool {
        let parts = text.split { !$0.isASCII || !($0.isLetter || $0.isNumber) }
        let readable = parts.filter { part in
            let shape = WordShape(part)
            return part.utf8.count >= 3 && !shape.hasDigit && (!shape.hasLower || !part.dropFirst().contains(where: \.isUppercase)) && shape.vowelShare >= 0.2
        }
        if readable.count >= 2 { return parts.contains { $0.utf8.count > 32 && looksRandom($0) } }
        let word = parts.joined(separator: ""), shape = WordShape(word)
        guard word.utf8.count >= minimum else { return false }
        if !shape.hasDigit { return shape.hasLower && shape.hasUpper ? shape.averageRun < 2.8 : shape.vowelShare < 0.2 }
        return shape.hasLower || shape.hasUpper ? shape.averageRun < 3.2 : word.utf8.count >= 24
    }

    // MARK: Words

    /// "resetPassword", "reset-password" and "reset_password" have the same two. Without accents, as addresses often are.
    private static func words(in text: String) -> [String] {
        var words: [String] = [], word = "", wasLower = false
        for character in text.folding(options: .diacriticInsensitive, locale: nil) {
            if !(character.isLetter || character.isNumber) || character.isUppercase && wasLower {
                if !word.isEmpty { words.append(word) }
                word = ""
            }
            if character.isLetter || character.isNumber { word += character.lowercased() }
            wasLower = character.isLowercase
        }
        return word.isEmpty ? words : words + [word]
    }

    /// Without its percent signs, also when they were written twice. `nil` when that is no text.
    private static func decoded(_ text: some StringProtocol) -> String? {
        guard text.contains("%") else { return String(text) }
        guard let once = String(text).removingPercentEncoding else { return nil }
        return once.removingPercentEncoding ?? once
    }
}
