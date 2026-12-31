import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI
import UniformTypeIdentifiers

/// What is known about a file without opening it.
nonisolated struct FileLook: Sendable {
    /// As the Finder shows it. `nil` when the file is not there.
    var icon: NSImage?
    var isMissing: Bool

    /// Away from the interface: a drive that does not answer takes seconds to say so.
    @concurrent static func of(_ url: URL) async -> FileLook {
        var url = url
        // What was known may be from before the file was moved.
        url.removeAllCachedResourceValues()
        guard let values = try? url.resourceValues(forKeys: [.effectiveIconKey]) else { return FileLook(icon: nil, isMissing: true) }
        return FileLook(icon: values.effectiveIcon as? NSImage, isMissing: false)
    }
}

/// The files that were on screen lately, so that scrolling back does not make them blink.
final class FileLooks {
    static let shared = FileLooks()
    private let looks = NSCache<NSString, Entry>()
    private let read: @Sendable (URL) async -> FileLook

    private final class Entry {
        let look: FileLook
        init(_ look: FileLook) { self.look = look }
    }

    /// - Parameter read: replaced where the files are invented.
    init(read: @escaping @Sendable (URL) async -> FileLook = { await FileLook.of($0) }) {
        self.read = read
        looks.countLimit = 200
    }

    func known(_ url: URL) -> FileLook? { looks.object(forKey: url.path as NSString)?.look }

    func look(at url: URL) async -> FileLook {
        let look = await read(url)
        looks.setObject(Entry(look), forKey: url.path as NSString)
        return look
    }
}

private nonisolated struct FileLooksKey: EnvironmentKey {
    static let defaultValue: FileLooks? = nil
}

nonisolated extension EnvironmentValues {
    /// `nil` for the files of this Mac.
    var fileLooks: FileLooks? {
        get { self[FileLooksKey.self] }
        set { self[FileLooksKey.self] = newValue }
    }
}

/// The icon of a file. The one of its type is there from the start, and stays when the file is gone.
struct FileIcon: View {
    let url: URL
    let size: CGFloat
    @State private var look: FileLook?
    @Environment(\.fileLooks) private var given

    private var looks: FileLooks { given ?? .shared }

    var body: some View {
        Image(nsImage: (look ?? looks.known(url))?.icon ?? Self.icon(ofType: url))
            .resizable().interpolation(.high)
            .frame(width: size, height: size)
            .saturation(isMissing ? 0 : 1)
            .opacity(isMissing ? 0.45 : 1)
            .task(id: url) { look = await looks.look(at: url) }
            .accessibilityHidden(true)
    }

    private var isMissing: Bool { (look ?? looks.known(url))?.isMissing == true }

    /// By its name alone, so it can be drawn before anything is known.
    private static func icon(ofType url: URL) -> NSImage {
        NSWorkspace.shared.icon(for: url.pathExtension.isEmpty ? .folder : UTType(filenameExtension: url.pathExtension) ?? .data)
    }
}

/// Covers a tile with several files: a click is a click, and a drag takes all of them. SwiftUI only drags one thing.
struct FilesDragSource: NSViewRepresentable {
    let files: [URL]
    let onClick: @MainActor () -> Void

    func makeNSView(context: Context) -> FilesDragView { FilesDragView() }

    func updateNSView(_ view: FilesDragView, context: Context) {
        view.files = files
        view.onClick = onClick
    }
}

final class FilesDragView: NSView, NSDraggingSource {
    var files: [URL] = []
    var onClick: @MainActor () -> Void = {}
    private var press: NSEvent?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { press = event }

    override func mouseDragged(with event: NSEvent) {
        guard let press else { return }
        let moved = hypot(event.locationInWindow.x - press.locationInWindow.x, event.locationInWindow.y - press.locationInWindow.y)
        guard moved > 3 else { return }
        self.press = nil
        let point = convert(press.locationInWindow, from: nil)
        let items = files.enumerated().map { index, file in
            let item = NSDraggingItem(pasteboardWriter: file as NSURL)
            let shift = CGFloat(min(index, 4)) * 5
            item.setDraggingFrame(
                CGRect(x: point.x - 24 + shift, y: point.y - 24 - shift, width: 48, height: 48),
                contents: FileLooks.shared.known(file)?.icon ?? NSWorkspace.shared.icon(for: UTType(filenameExtension: file.pathExtension) ?? .data)
            )
            return item
        }
        _ = beginDraggingSession(with: items, event: press, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        guard press != nil else { return }
        press = nil
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // The files belong to the person. A copy never takes them away from where they are.
        .copy
    }
}
