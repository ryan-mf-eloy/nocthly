import AppKit
import NocthlyDesign
import SwiftUI
import WebKit

/// A web view that opens no window of its own: no context menu, no Look Up, no link preview, no tooltip, no drops.
final class PanelWebView: WKWebView, NSViewToolTipOwner, TakesKeyboard {
    var onTouch: (() -> Void)?
    /// Whether what is under the pointer scrolls by itself. Otherwise the wheel moves the conversation around the app.
    var scrollsInside = false

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        isInspectable = false
        allowsLinkPreview = false
        allowsMagnification = false
        allowsBackForwardNavigationGestures = false
        underPageBackgroundColor = .clear
        // There is no public way to let the panel show through a web view on the Mac. Checked first, so that a WebKit
        // without it only costs a dark rectangle.
        if responds(to: NSSelectorFromString("_setDrawsBackground:")) { setValue(false, forKey: "drawsBackground") }
        unregisterDraggedTypes()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func mouseDown(with event: NSEvent) {
        // Control and click is the other way to ask for the context menu.
        guard !event.modifierFlags.contains(.control) else { return }
        onTouch?()
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {}
    override func contextMenuKeyDown(_ event: NSEvent) {}
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) { menu.removeAllItems() }
    override func quickLook(with event: NSEvent) {}

    override func scrollWheel(with event: NSEvent) {
        if scrollsInside || abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) {
            super.scrollWheel(with: event)
        } else {
            nextResponder?.scrollWheel(with: event)
        }
    }

    /// WebKit asks this of itself for every `title` and every cut text. The page draws its own.
    func view(
        _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?
    ) -> String { "" }
}

/// Puts the view of a page in SwiftUI.
struct AppPageView: NSViewRepresentable {
    let page: any AppPage

    func makeNSView(context: Context) -> NSView { page.view }
    func updateNSView(_ view: NSView, context: Context) {}
}
