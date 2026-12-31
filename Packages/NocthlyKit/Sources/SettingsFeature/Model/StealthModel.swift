import Foundation
import NocthlyCore
import Observation

/// The result of the hiding self-test in words. Never promises more than what was measured.
nonisolated struct StealthPresentation: Equatable, Sendable {
    enum Tone: Sendable { case good, warning, unknown, off }

    var tone: Tone
    var title: String
    /// Empty when the title says it all.
    var message: String

    init(_ status: StealthStatus) {
        switch status {
        case .hidden:
            tone = .good
            title = L("Oculto nas capturas modernas", "Hidden from modern captures")
            message = ""
        case .notGuaranteed:
            tone = .warning
            title = L("Este macOS mostra o Nocthly", "This macOS shows Nocthly")
            message = L("O teste enxergou o painel. Feche o Nocthly antes de compartilhar a tela.",
                        "The test could see the panel. Close Nocthly before you share your screen.")
        case .inconclusive(let reason):
            tone = .unknown
            title = L("Não foi possível verificar", "Could not check")
            message = reason
        case .off:
            tone = .off
            title = L("Ocultação desligada", "Hiding is off")
            message = L("O painel aparece em capturas e compartilhamentos como qualquer janela.",
                        "The panel shows up in captures and screen sharing like any other window.")
        }
    }

    /// Goes with every result.
    static var caveat: String {
        L("Apps com APIs antigas de captura ainda podem mostrar o painel. Os pontos laranja e roxo do macOS sempre aparecem.",
          "Apps with old capture APIs may still show the panel. The orange and purple dots of macOS always appear.")
    }
}

@Observable
final class StealthModel {
    private(set) var status: StealthStatus
    private(set) var isRunning = false
    /// Whether the self-test ran while this screen was open.
    private(set) var didRun = false
    @ObservationIgnored private let system: any SystemActions
    @ObservationIgnored private let settings: SettingsStore
    /// The windows are recreated right after the setting changes; the test needs the new ones.
    @ObservationIgnored private let settling: Duration

    init(system: any SystemActions, settings: SettingsStore, settling: Duration = .milliseconds(300)) {
        self.system = system
        self.settings = settings
        self.settling = settling
        status = system.stealthStatus
    }

    /// Reads the last result, and tests by itself when there is none and no permission is missing.
    func load(canCapture: Bool) async {
        status = system.stealthStatus
        guard canCapture, isHidden, !didRun, case .inconclusive = status else { return }
        await run()
    }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        // On its own: whoever looks at another section and comes back finds the test going on, or its result.
        let result = await Task { await system.runStealthProbe() }.value
        isRunning = false
        // Turned off meanwhile: the result is about windows that are gone.
        guard isHidden else { return }
        status = result
        didRun = true
    }

    var isHidden: Bool {
        get { settings.settings.privacy.hidesFromCapture }
        set {
            settings.settings.privacy.hidesFromCapture = newValue
            Task { await setHidden(newValue) }
        }
    }

    func setHidden(_ hidden: Bool) async {
        settings.settings.privacy.hidesFromCapture = hidden
        guard hidden else {
            status = .off
            return
        }
        do { try await Task.sleep(for: settling) } catch { return }
        await run()
    }
}
