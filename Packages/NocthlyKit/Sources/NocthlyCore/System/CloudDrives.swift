import Foundation

/// Finds the cloud drives of this Mac by the folders their apps keep in the usual places.
///
/// Listing what is inside a drive makes macOS ask the person, so this only reads the names around them.
public struct CloudDrives: Sendable {
    private let home: URL
    private let languages: [String]

    /// - Parameter languages: of the system, the most wanted first. Google names its folder in one of them.
    public init(home: URL = .homeDirectory, languages: [String] = Locale.preferredLanguages) {
        self.home = home
        self.languages = languages
    }

    private struct Drive {
        var id: String
        var name: String
        /// How its folders start inside `~/Library/CloudStorage`.
        var prefix: String
        /// Where it was before macOS had a place for drives. People also keep links with these names.
        var formerNames: [String]
        var website: String
    }

    private static let drives = [
        Drive(id: googleID, name: "Google Drive", prefix: "GoogleDrive", formerNames: ["Google Drive"], website: "https://www.google.com/drive/download/"),
        Drive(id: "dropbox", name: "Dropbox", prefix: "Dropbox", formerNames: ["Dropbox"], website: "https://www.dropbox.com/install"),
        Drive(id: "onedrive", name: "OneDrive", prefix: "OneDrive", formerNames: ["OneDrive"], website: "https://www.microsoft.com/microsoft-365/onedrive/download"),
        Drive(id: "box", name: "Box", prefix: "Box", formerNames: ["Box", "Box Sync"], website: "https://www.box.com/resources/downloads"),
    ]
    private static let googleID = "google-drive"

    private struct Found {
        var folder: URL
        /// What follows the prefix: "ana@example.com", "Personal", "Acme".
        var account: String
    }

    // MARK: Places

    /// - Parameters:
    ///   - mac: the folder of this Mac to offer.
    ///   - chosen: the general folder in use, which tells how Google called its folder here.
    public func locations(mac: URL, chosen: URL? = nil) -> [StorageLocation] {
        let iCloud = home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
        var places = [StorageLocation(
            id: "icloud", name: "iCloud Drive", root: FolderAccess.isFolder(iCloud) ? iCloud : nil,
            website: URL(string: "https://support.apple.com/118443")
        )]
        for drive in Self.drives {
            let website = URL(string: drive.website), found = found(drive)
            if found.isEmpty { places.append(StorageLocation(id: drive.id, name: drive.name, root: nil, website: website)) }
            let labels = Self.labels(found.map(\.account))
            for (item, label) in zip(found, labels) {
                places.append(StorageLocation(
                    id: found.count > 1 ? "\(drive.id):\(item.account)" : drive.id, name: drive.name,
                    account: found.count > 1 ? label : nil,
                    root: drive.id == Self.googleID ? googleRoot(item.folder, chosen: chosen) : item.folder, website: website
                ))
            }
        }
        return [StorageLocation(id: StorageLocation.macID, name: L("Este Mac", "This Mac"), root: mac)]
            + places.filter(\.isInstalled) + places.filter { !$0.isInstalled }
    }

    private var cloudStorage: URL { home.appending(path: "Library/CloudStorage", directoryHint: .isDirectory) }

    private func found(_ drive: Drive) -> [Found] {
        let modern = Self.folders(in: cloudStorage).compactMap { name -> Found? in
            guard let account = Self.account(in: name, prefix: drive.prefix) else { return nil }
            return Found(folder: cloudStorage.appending(path: name, directoryHint: .isDirectory), account: account)
        }
        // A folder left behind by an old version of the drive's app no longer goes anywhere.
        guard modern.isEmpty else { return modern }
        return drive.formerNames.lazy.map { home.appending(path: $0, directoryHint: .isDirectory) }
            .first(where: FolderAccess.isFolder).map { [Found(folder: $0, account: "")] } ?? []
    }

    /// "Dropbox", "Dropbox-Personal" and "Dropbox (Acme)" are drives. Libraries of a team that OneDrive also shows are
    /// not the person's own.
    private static func account(in name: String, prefix: String) -> String? {
        guard name.hasPrefix(prefix) else { return nil }
        let rest = name.dropFirst(prefix.count)
        if rest.isEmpty { return "" }
        guard let first = rest.first, "- (".contains(first), !rest.hasPrefix("-SharedLibraries") else { return nil }
        return rest.trimmingCharacters(in: CharacterSet(charactersIn: "- ()"))
    }

    private static func folders(in folder: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { !$0.hasPrefix(".") && FolderAccess.isFolder(folder.appending(path: $0)) }.sorted()
    }

    // MARK: Accounts

    /// Short names that still tell the accounts apart: "ana" for a personal address, "acme" for one of a company.
    static func labels(_ accounts: [String]) -> [String] {
        let short = accounts.map { account -> String in
            if account.isEmpty { return L("Principal", "Main") }
            if account == "Personal" { return L("Pessoal", "Personal") }
            let parts = account.split(separator: "@", maxSplits: 1).map(String.init)
            guard parts.count == 2, let company = parts[1].split(separator: ".").first else { return account }
            return ["gmail", "googlemail"].contains(company.lowercased()) ? parts[0] : String(company)
        }
        return zip(short, accounts).map { label, account in
            short.count { $0 == label } > 1 && !account.isEmpty ? account : label
        }
    }

    // MARK: Google

    /// The names of "My Drive". Only this folder of the drive takes files.
    private static let googleNames = [
        "en": "My Drive", "pt": "Meu Drive", "pt-PT": "O meu disco", "es": "Mi unidad", "fr": "Mon Drive", "de": "Meine Ablage",
        "it": "Il mio Drive",
    ]

    /// Google follows the language of the system. A wrong guess is put right by `settled(_:)`, once the person chose it.
    private func googleRoot(_ drive: URL, chosen: URL?) -> URL {
        // The old folder of Google Drive is "My Drive" itself.
        guard drive.deletingLastPathComponent().path == cloudStorage.path else { return drive }
        if let chosen, let name = Self.child(of: drive, towards: chosen) { return drive.appending(path: name, directoryHint: .isDirectory) }
        let guess = languages.lazy.compactMap { Self.googleNames[$0] ?? Self.googleNames[String($0.prefix { $0 != "-" })] }.first
        return drive.appending(path: guess ?? "My Drive", directoryHint: .isDirectory)
    }

    /// The folder with the name Google really gave to "My Drive" here. Anything else comes back as it is.
    ///
    /// It looks inside the drive, so macOS may ask the person: only for the folder they chose.
    /// - Parameter takesFiles: whether a folder can be written to, for names not known here.
    public func settled(_ folder: URL, takesFiles: (URL) -> Bool = { (try? FolderAccess.probe($0)) != nil }) -> URL {
        guard let drive = Self.child(of: cloudStorage, towards: folder), drive.hasPrefix("GoogleDrive") else { return folder }
        let root = cloudStorage.appending(path: drive, directoryHint: .isDirectory)
        guard let name = Self.child(of: root, towards: folder), !FolderAccess.isFolder(root.appending(path: name)) else { return folder }
        let names = Self.folders(in: root)
        guard let real = names.first(where: { Self.googleNames.values.contains($0) })
            ?? names.first(where: { takesFiles(root.appending(path: $0, directoryHint: .isDirectory)) }) else { return folder }
        let rest = folder.standardizedFileURL.pathComponents.dropFirst(root.standardizedFileURL.pathComponents.count + 1)
        return rest.reduce(root.appending(path: real, directoryHint: .isDirectory)) { $0.appending(path: $1, directoryHint: .isDirectory) }
    }

    /// The next name on the way from a folder to one inside it.
    private static func child(of folder: URL, towards inner: URL) -> String? {
        let outer = folder.standardizedFileURL.pathComponents, path = inner.standardizedFileURL.pathComponents
        return path.count > outer.count && path.starts(with: outer) ? path[outer.count] : nil
    }
}
