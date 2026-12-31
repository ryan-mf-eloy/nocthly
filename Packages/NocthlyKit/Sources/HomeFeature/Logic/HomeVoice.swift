import NocthlyCore

/// The microphone of the line in Home. The screen and its text go away every time the panel closes, and it also closes
/// while macOS asks for the microphone, so this stays and gives back what was said.
enum HomeVoice {
    private static var current: FieldDictation?

    static func shared(_ services: AppServices, settings: SettingsStore) -> FieldDictation {
        if let current, current.belongs(to: services) { return current }
        let voice = FieldDictation(services, settings: settings, keepsText: true)
        current = voice
        return voice
    }
}
