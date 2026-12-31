import Foundation
import NocthlyCore

nonisolated extension MediaSourceState {
    /// What is in the way, in one line. `nil` when nothing is.
    public var problem: String? {
        switch self {
        case .everyApp, .off: nil
        case .someApps: L("Só aparecem Música, Spotify, TV, QuickTime e VLC", "Only Music, Spotify, TV, QuickTime and VLC show up")
        case .denied(let app): L("Falta a permissão para controlar o app \(app)", "\(app) needs your permission to be controlled")
        }
    }

    /// The page of System Settings with the switch that `denied` is about.
    public static let automationSettings = PrivacyPage.addresses("Privacy_Automation").first
}
