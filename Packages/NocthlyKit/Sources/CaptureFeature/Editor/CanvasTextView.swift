import AppKit
import NocthlyCapture

/// The field over the image while text is typed: same font, size and place as the finished text.
final class CanvasTextView: NSTextView {
    private var onFinish: () -> Void = {}

    convenience init(onFinish: @escaping () -> Void) {
        self.init(frame: .zero)
        self.onFinish = onFinish
        isRichText = false
        allowsUndo = true
        drawsBackground = false
        isHorizontallyResizable = false
        isVerticallyResizable = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        // Both would open windows of their own, visible in screen sharing.
        writingToolsBehavior = .none
        inlinePredictionType = .no
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        wantsLayer = true
    }

    func show(_ typing: AnnotationEditorModel.TextEditing, viewport: EditorViewport) {
        let style = typing.style
        let zoom = viewport.zoom
        let color = style.isFilled ? style.color.contrasting : style.color
        let nsColor = NSColor(
            srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha
        )
        font = .boldSystemFont(ofSize: max(4, style.fontSize * zoom))
        textColor = nsColor
        insertionPointColor = nsColor
        let inset = style.isFilled ? style.fontSize * 0.35 * zoom : 0
        textContainerInset = NSSize(width: inset, height: inset)
        layer?.backgroundColor = style.isFilled ? style.color.cgColor : nil
        layer?.cornerRadius = style.fontSize * 0.3 * zoom

        let text = typing.text.isEmpty ? " " : typing.text
        // A line that ends in a break has no width of its own yet.
        let size = AnnotationRenderer.textSize(text.last == "\n" ? text + " " : text, style: style)
        let origin = viewport.toView(typing.origin)
        frame = CGRect(
            x: origin.x, y: origin.y,
            width: (size.width + style.fontSize * 0.7) * zoom + 2, height: max(size.height, style.fontSize * 1.3) * zoom + 2
        )
    }

    /// Return finishes. With Shift or Option it breaks the line.
    override func insertNewline(_ sender: Any?) {
        let modifiers = NSApplication.shared.currentEvent?.modifierFlags ?? []
        if modifiers.contains(.shift) || modifiers.contains(.option) {
            super.insertNewline(sender)
        } else {
            onFinish()
        }
    }

    override func cancelOperation(_ sender: Any?) { onFinish() }

    /// The list of completions is a window too.
    override func complete(_ sender: Any?) {}

    /// The system menu is a window that screen sharing would show.
    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
}
