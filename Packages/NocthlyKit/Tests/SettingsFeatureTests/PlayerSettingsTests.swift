import NocthlyCore
@testable import SettingsFeature
import Testing

@MainActor
@Suite("Player settings")
struct PlayerSettingsTests {
    @Test(arguments: [("spotify", SettingID.playerSource), ("podcast", .player), ("faixa", .playerTracks), ("new track", .playerTracks), ("barras", .playerWhenClosed), ("oficiais", .playerOfficial)])
    func theyAreFoundByWhatPeopleCallThem(query: String, setting: SettingID) {
        #expect(SettingsSearch.results(for: query).first == setting)
    }

    @Test func theyAreAllInOneSection() {
        #expect(SettingID.allCases.filter { $0.section == .player } == [.player, .playerWhenClosed, .playerTracks, .playerOfficial, .playerSource])
    }
}
