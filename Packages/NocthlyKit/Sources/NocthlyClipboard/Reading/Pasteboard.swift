import Foundation
import NocthlyCore

/// What macOS says about reading what other apps copied.
enum PasteboardAccess: Sendable {
    /// It never came up. The first reading may ask the person.
    case undecided
    /// Every reading asks the person.
    case asks
    case allowed, denied
}

/// A colour of the system, in sRGB from 0 to 1.
struct PasteColor: Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    var hex: String {
        "#" + [red, green, blue].map { part in
            let byte = String(Int((min(max(part, 0), 1) * 255).rounded()), radix: 16, uppercase: true)
            return byte.count == 1 ? "0" + byte : byte
        }.joined()
    }
}

@MainActor
protocol PasteboardItem {
    var types: [String] { get }
    /// `nil` when there is nothing of that type, or macOS does not let it be read.
    func data(for type: String) -> Data?
}

/// The clipboard. Asking for types and for the change count reads nothing of what was copied.
@MainActor
protocol Pasteboard: AnyObject {
    /// Goes up when an app starts to write, and not again when it is done.
    var changeCount: Int { get }
    var access: PasteboardAccess { get }
    /// Of everything on it, old names included. Empty when an app emptied it.
    var types: [String] { get }
    var items: [any PasteboardItem] { get }
    /// The first colour on it.
    var color: PasteColor? { get }
    /// - Parameter mark: a type without content that goes along with every item.
    /// - Returns: whether macOS took it.
    func write(_ payload: ClipPayload, mark: String) -> Bool
}
