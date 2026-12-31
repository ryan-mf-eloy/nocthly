import AppKit
import ConnectionsFeature
import NocthlyCore
import NocthlyMCP
import NocthlyNotch

/// What exists before the services do: they need the system actions and a way to ask, and the shell needs them.
public final class ShellFoundation {
    public let settings: SettingsStore
    public let notch = NotchModel()
    public let actions: ShellActions
    let certificates = CertificateDesk()
    let factory: StealthWindowFactory
    let probe: StealthProbe
    /// Set by the shell once the notch is on a screen.
    var currentScreen: () -> NSScreen? = { NSScreen.main }

    public init(settings: SettingsStore) {
        self.settings = settings
        factory = StealthWindowFactory(hidesFromCapture: settings.settings.privacy.hidesFromCapture)
        probe = StealthProbe(factory: factory)
        actions = ShellActions(notch: notch, factory: factory, probe: probe)
    }

    /// Asks the person whether to trust the certificate of an app on this Mac.
    public func confirmCertificate(_ request: LocalCertificateRequest) async -> Bool {
        await certificates.ask(CertificateQuestion(
            connectionName: request.connectionName, address: request.address, fingerprint: request.fingerprint,
            isChange: request.isChange
        ))
    }

    /// The display the notch is on, for tools that look at the screen.
    public func currentDisplay() -> UInt32? { currentScreen()?.displayID }
}
