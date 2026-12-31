import AppKit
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

extension View {
    /// Gives the keyboard to the first field of a scene, as a click would do. AppKit then draws the field in another way.
    public func keyboardInFirstField() -> some View {
        background { FirstFieldFinder().accessibilityHidden(true) }
    }
}

private struct FirstFieldFinder: NSViewRepresentable {
    func makeNSView(context: Context) -> FirstFieldFinderView { FirstFieldFinderView() }
    func updateNSView(_ view: FirstFieldFinderView, context: Context) {}
}

private final class FirstFieldFinderView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        Task { [weak self] in
            // The field can be made after this view.
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(50))
                guard let window = self?.window else { return }
                guard let field = Self.field(in: window.contentView) else { continue }
                window.makeFirstResponder(field)
                return
            }
        }
    }

    private static func field(in view: NSView?) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        for child in view?.subviews ?? [] {
            if let found = field(in: child) { return found }
        }
        return nil
    }
}
