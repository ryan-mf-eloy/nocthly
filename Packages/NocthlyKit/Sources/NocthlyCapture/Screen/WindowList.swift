import CoreGraphics
import Foundation
import NocthlyCore

enum WindowList {
    /// Smaller windows are palettes, tooltips and helpers without content of their own.
    static let minimumSize = CGSize(width: 80, height: 60)

    /// Drops what nobody would want to capture and puts the rest front to back. Windows missing from
    /// `frontToBack` go last, in the order they came.
    static func arranged(_ windows: [CapturableWindow], frontToBack: [UInt32]) -> [CapturableWindow] {
        let ranks = Dictionary(zip(frontToBack, 0...), uniquingKeysWith: { first, _ in first })
        return windows
            .filter { window in
                !window.title.allSatisfy(\.isWhitespace)
                    && window.frame.width >= minimumSize.width && window.frame.height >= minimumSize.height
            }
            .enumerated()
            .sorted { (ranks[$0.element.id] ?? .max, $0.offset) < (ranks[$1.element.id] ?? .max, $1.offset) }
            .map(\.element)
    }
}
