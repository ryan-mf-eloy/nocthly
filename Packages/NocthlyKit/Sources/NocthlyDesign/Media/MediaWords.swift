import Foundation
import NocthlyCore

nonisolated extension MediaSourceState {
    /// What is in the way, in one line. `nil` when nothing is.
    public var problem: String? {
        switch self {
        case .everyApp, .off: nil
        case .someApps: L("Neste macOS, só Música e Spotify aparecem", "On this macOS, only Music and Spotify show up")
        case .denied(let app): L("Falta a permissão para controlar o app \(app)", "\(app) needs your permission to be controlled")
        case .unavailable: L("Este macOS não deixa ver o que toca", "This macOS does not show what is playing")
        }
    }

    /// The page of System Settings with the switch that `denied` is about.
    public static let automationSettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
}
