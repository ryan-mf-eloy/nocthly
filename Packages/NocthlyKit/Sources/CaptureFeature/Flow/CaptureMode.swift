import Foundation
import NocthlyCore
import SwiftUI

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

nonisolated extension CaptureTarget {
    /// How it was pointed at.
    var mode: CaptureMode {
        switch self {
        case .region: .area
        case .window: .window
        case .display: .screen
        }
    }
}

/// The ways to begin, in the header of the library.
nonisolated enum CaptureStart: String, CaseIterable, Hashable, Sendable {
    case area, window, screen, record

    private static let key = "capture.lastStart"

    init(_ purpose: CapturePurpose, _ mode: CaptureMode) {
        self = switch (purpose, mode) {
        case (.recording, _): .record
        case (.screenshot, .area): .area
        case (.screenshot, .window): .window
        case (.screenshot, .screen): .screen
        }
    }

    var title: String {
        switch self {
        case .area: CaptureMode.area.title
        case .window: CaptureMode.window.title
        case .screen: CaptureMode.screen.title
        case .record: L("Gravar", "Record")
        }
    }

    var symbol: String {
        switch self {
        case .area: CaptureMode.area.symbol
        case .window: CaptureMode.window.symbol
        case .screen: CaptureMode.screen.symbol
        case .record: "record.circle"
        }
    }

    /// The one used last is the first.
    static func ordered(last: CaptureStart?) -> [CaptureStart] {
        guard let last else { return allCases }
        return [last] + allCases.filter { $0 != last }
    }

    static func last(in defaults: UserDefaults) -> CaptureStart? { defaults.string(forKey: key).flatMap(CaptureStart.init) }
    func remember(in defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
}

/// The shortcuts that start a capture from any app, as the person set them. The shell fills them in.
public nonisolated struct CaptureKeys: Hashable, Sendable {
    /// Symbols in a row, e.g. "⌃⌥4".
    public var area: String?
    public var record: String?

    public init(area: String? = nil, record: String? = nil) {
        // A shortcut that was cleared has no keys.
        self.area = area?.isEmpty == true ? nil : area
        self.record = record?.isEmpty == true ? nil : record
    }
}

private nonisolated struct CaptureKeysKey: EnvironmentKey {
    static let defaultValue = CaptureKeys()
}

nonisolated extension EnvironmentValues {
    public var captureKeys: CaptureKeys {
        get { self[CaptureKeysKey.self] }
        set { self[CaptureKeysKey.self] = newValue }
    }
}
