/// Apps whose copies are never kept. Several of them do not say that what they copy is a secret.
enum PasswordApps {
    /// The name of the app when it is one of them. The helpers of an app start with the same identifier.
    static func name(of bundleID: String) -> String? {
        let id = bundleID.lowercased()
        return known.first { id.hasPrefix($0.id) }?.name
    }

    /// Whether a page of a browser is one of a password manager: its extension, the list of the browser itself, or its site.
    static func isPage(_ address: String) -> Bool {
        let parts = address.lowercased().split(separator: "/", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, parts[1].isEmpty else { return false }
        let host = parts[2].prefix { !"/?#".contains($0) }
        // Pages of a site cannot copy as an extension, and the extensions that copy are nearly all password managers.
        return parts[0].hasSuffix("-extension:") || sites.contains { host == $0 || $0.hasPrefix(".") && host.hasSuffix($0) }
            && !["support", "www", "blog", "developer"].contains(host.prefix { $0 != "." })
    }

    private static let sites = [
        "password-manager", "passwords.google.com", ".1password.com", ".1password.ca", ".1password.eu", "vault.bitwarden.com", "vault.bitwarden.eu",
        "app.dashlane.com", "lastpass.com", "pass.proton.me", "app.nordpass.com", "keepersecurity.com", "keepersecurity.eu", "vault.zoho.com",
    ]

    /// The start of each identifier, in lowercase.
    private static let known: [(id: String, name: String)] = [
        ("com.apple.passwords", "Passwords"),
        ("com.apple.keychainaccess", "Keychain Access"),
        ("com.1password.", "1Password"),
        ("com.agilebits.onepassword", "1Password"),
        ("com.bitwarden.", "Bitwarden"),
        ("com.dashlane.", "Dashlane"),
        ("com.lastpass.", "LastPass"),
        ("org.keepassxc.", "KeePassXC"),
        ("org.keepassx.", "KeePassXC"),
        ("com.keepassium.", "KeePassium"),
        ("com.markmcguill.strongbox", "Strongbox"),
        ("in.sinew.enpass", "Enpass"),
        ("com.keepersecurity.", "Keeper"),
        ("com.callpod.keepermac", "Keeper"),
        ("com.nordsec.nordpass", "NordPass"),
        ("me.proton.pass", "Proton Pass"),
        ("com.sibersystems.roboform", "RoboForm"),
        ("net.antelle.keeweb", "KeeWeb"),
        ("com.hicknhacksoftware.macpass", "MacPass"),
        ("com.outercorner.secrets", "Secrets"),
        ("com.mseven.msecure", "mSecure"),
        ("com.safeincloud.", "SafeInCloud"),
        ("app.elpass.", "Elpass"),
        ("app.padloc", "Padloc"),
        ("pw.buttercup.", "Buttercup"),
        ("org.ijhack.qtpass", "QtPass"),
        // One-time codes.
        ("com.authy.", "Authy"),
        ("com.neilsardesai.step-two", "Step Two"),
        ("io.ente.auth", "Ente Auth"),
        ("me.proton.authenticator", "Proton Authenticator"),
        ("com.yubico.yubioath", "Yubico Authenticator"),
        ("com.okta.mobile", "Okta Verify"),
    ]
}
