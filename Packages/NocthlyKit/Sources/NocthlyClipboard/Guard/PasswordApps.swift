/// Apps whose copies are never kept. Several of them do not say that what they copy is a secret.
enum PasswordApps {
    /// The name of the app when it is one of them. The helpers of an app start with the same identifier.
    static func name(of bundleID: String) -> String? {
        let id = bundleID.lowercased()
        return known.first { id.hasPrefix($0.id) }?.name
    }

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
        ("com.yubico.yubioath", "Yubico Authenticator"),
        ("com.okta.mobile", "Okta Verify"),
    ]
}
