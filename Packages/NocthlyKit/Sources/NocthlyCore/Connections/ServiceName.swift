/// The names that services have in each language.
public enum ServiceName {
    /// - Parameter name: as in the catalog. One that the person gave stays as it is.
    public static func localized(_ name: String, id: String?) -> String {
        id == "google-calendar" && name == "Google Calendar" ? L("Google Agenda", "Google Calendar") : name
    }
}

extension CatalogEntry {
    /// The name to show. `name` is the one to compare and to keep.
    public var title: String { ServiceName.localized(name, id: id) }
}
