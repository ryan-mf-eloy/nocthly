import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What matters now, and the fastest way to ask. Made for the area below the notch: 660 × 194 points or more.
public struct HomeRootView: View {
    @State private var model: HomeModel
    @State private var toast: NToastItem?

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.init(model: HomeModel(services: services, notch: notch, settings: settings))
    }

    init(model: HomeModel) {
        _model = State(initialValue: model)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: NTheme.Space.s) {
                AskBar(model: model)
                QuickActions(model: model, onFailure: { report($0) })
            }
            // The bar grows over what is below it.
            .zIndex(1)
            CardRow(model: model, onFailure: { report($0) })
            RecentRow(model: model)
        }
        .padding(.horizontal, NTheme.Space.xl)
        .padding(.top, NTheme.Space.s)
        .padding(.bottom, NTheme.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .nToast($toast)
        .task { await model.run() }
    }

    private func report(_ error: any Error) {
        toast = NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle")
    }
}

/// New note, screenshot and recording, always in the same place.
private struct QuickActions: View {
    let model: HomeModel
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        HStack(spacing: 6) {
            NIconButton("square.and.pencil", label: L("Nova nota", "New note"), kind: .surface, side: 36) {
                Task { do { try await model.createNote() } catch { onFailure(error) } }
            }
            NIconButton("camera.viewfinder", label: L("Capturar a tela", "Take a screenshot"), kind: .surface, side: 36) {
                model.beginScreenshot()
            }
            if model.recordingSince == nil {
                NIconButton("record.circle", label: L("Gravar a tela", "Record the screen"), kind: .surface, side: 36) {
                    model.beginRecording()
                }
            }
        }
        .nAnimation(.control, value: model.recordingSince == nil)
    }
}
