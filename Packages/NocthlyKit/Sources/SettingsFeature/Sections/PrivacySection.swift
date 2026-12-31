import NocthlyCore
import NocthlyDesign
import SwiftUI

struct PrivacySection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        SettingsPage {
            HidingGroup(model: model)
            DataFlow(model: model).setting(.dataFlow)
            PermissionLines(services: model.services).setting(.permissions)
            SettingsLines {
                AllowedTools(model: model).setting(.allowedTools)
                ErasureFold(model: model).setting(.erasure)
            }
            AppFooter(model: model)
        }
        .task { await model.permissions.refresh([.screenRecording]) }
        // Also right after it is allowed, which is when the test can run for the first time.
        .task(id: model.permissions.phase(of: .screenRecording)) {
            await model.stealth.load(canCapture: model.permissions.phase(of: .screenRecording).isGranted)
        }
        .task { await model.watchConnections() }
        .task { await model.erasure.load() }
        .task { await model.calls.watch() }
        .task { await model.storage.load() }
    }
}
