import NocthlyCore
import NocthlyDesign
import SwiftUI

public struct ConnectionsRootView: View {
    private let services: AppServices
    private let notch: NotchModel
    private let settings: SettingsStore

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.services = services
        self.notch = notch
        self.settings = settings
    }

    public var body: some View {
        Color.clear
    }
}
