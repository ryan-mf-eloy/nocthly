import SwiftUI

/// One screen state to render in CI and compare with the design.
public struct SnapshotScene: Identifiable {
    public var name: String
    public var size: CGSize
    public var view: AnyView
    public var id: String { name }

    /// - Parameter size: size of the content, without the notch panel around it.
    public init(_ name: String, size: CGSize, @ViewBuilder view: () -> some View) {
        self.name = name
        self.size = size
        self.view = AnyView(view())
    }
}
