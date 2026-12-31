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
                if model.services.exporter != nil { export.setting(.export) }
                ErasureFold(model: model).setting(.erasure)
            }
            AppFooter(model: model)
        }
        .modifier(FolderPicking(model: model))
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

    private var export: some View {
        SettingsRow(SettingID.export.title, detail: L("Em Markdown e JSON, sem as chaves", "In Markdown and JSON, without the keys")) {
            NButton(L("Exportar", "Export"), size: .small, isLoading: model.isExporting) { model.chooseFolder(for: .export) }
                .disabled(model.isExporting)
                .accessibilityLabel(SettingID.export.title)
        }
    }
}
