import NocthlyCore

/// What the person points at.
public nonisolated enum CaptureMode: String, CaseIterable, Hashable, Sendable {
    case area, window, screen

    var title: String {
        switch self {
        case .area: L("Área", "Area")
        case .window: L("Janela", "Window")
        case .screen: L("Tela", "Screen")
        }
    }

    var symbol: String {
        switch self {
        case .area: "rectangle.dashed"
        case .window: "macwindow"
        case .screen: "display"
        }
    }
}

/// What is done with it.
public nonisolated enum CapturePurpose: String, CaseIterable, Hashable, Sendable {
    case screenshot, recording
}
