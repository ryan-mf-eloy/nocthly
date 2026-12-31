#if os(macOS)
import AppKit
import Carbon.HIToolbox
import ImageIO
import NocthlyCore
import UniformTypeIdentifiers

extension ClipboardWatcher {
    /// Watches the general pasteboard of this Mac.
    /// - Parameter app: this app. What it copies itself goes in with its name when it says it was the one.
    public convenience init(clips: any ClipsRepository, settings: SettingsStore, app: Clip.Source? = Clip.Source.thisApp) {
        self.init(
            clips: clips, settings: settings, pasteboard: SystemPasteboard(), world: SystemWorld(), app: app, compress: SystemPasteboard.png
        )
    }
}

extension Clip.Source {
    public static var thisApp: Clip.Source? { Clip.Source(.current) }

    fileprivate init?(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier else { return nil }
        self.init(bundleID: id, name: app.localizedName ?? id)
    }
}

@MainActor
private final class SystemPasteboard: Pasteboard {
    private let board = NSPasteboard.general

    var changeCount: Int { board.changeCount }
    var types: [String] { board.types?.map(\.rawValue) ?? [] }
    var items: [any PasteboardItem] { board.pasteboardItems?.map(SystemPasteboardItem.init) ?? [] }

    var access: PasteboardAccess {
        switch board.accessBehavior {
        case .ask: .asks
        case .alwaysAllow: .allowed
        case .alwaysDeny: .denied
        default: .undecided
        }
    }

    var color: PasteColor? {
        NSColor(from: board)?.usingColorSpace(.sRGB).map { PasteColor(red: $0.redComponent, green: $0.greenComponent, blue: $0.blueComponent) }
    }

    func write(_ payload: ClipPayload, mark: String) -> Bool {
        let items = payload.items.map { content in
            let item = NSPasteboardItem()
            for part in content.representations { item.setData(part.data, forType: .init(part.type)) }
            item.setData(Data(), forType: .init(mark))
            return item
        }
        board.clearContents()
        return board.writeObjects(items)
    }

    /// Smaller by far, with the same pixels and the same size in points.
    nonisolated static func png(from tiff: Data) -> Data? {
        let result = NSMutableData()
        guard let source = CGImageSourceCreateWithData(tiff as CFData, nil),
              let destination = CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, nil)
        return CGImageDestinationFinalize(destination) ? result as Data : nil
    }
}

private struct SystemPasteboardItem: PasteboardItem {
    let item: NSPasteboardItem

    var types: [String] { item.types.map(\.rawValue) }

    func data(for type: String) -> Data? {
        let data = item.data(forType: .init(type))
        guard type == PasteType.file, let data else { return data }
        // The Finder writes a number that only means something to this Mac, and only while the file stays on its disk.
        guard let path = NSURL(dataRepresentation: data, relativeTo: nil).filePathURL else { return data }
        return path.dataRepresentation
    }
}

@MainActor
private final class SystemWorld: ClipboardWorld {
    var frontApp: Clip.Source? { NSWorkspace.shared.frontmostApplication.flatMap(Clip.Source.init) }
    var isSecureInputOn: Bool { IsSecureEventInputEnabled() }

    var idleTime: TimeInterval {
        // Any kind of event. It has no name in Swift.
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    nonisolated func events() -> AsyncStream<WorldEvent> {
        AsyncStream { continuation in
            let events: [(Notification.Name, WorldEvent)] = [
                (NSWorkspace.screensDidSleepNotification, .away(.screenOff)), (NSWorkspace.screensDidWakeNotification, .back(.screenOff)),
                (NSWorkspace.willSleepNotification, .away(.asleep)), (NSWorkspace.didWakeNotification, .back(.asleep)),
                (NSWorkspace.sessionDidResignActiveNotification, .away(.otherUser)),
                (NSWorkspace.sessionDidBecomeActiveNotification, .back(.otherUser)),
            ]
            var tasks = events.map { name, event in
                Task { for await _ in NSWorkspace.shared.notificationCenter.notifications(named: name).map({ _ in }) { continuation.yield(event) } }
            }
            // Not documented, so nothing depends on them: `loginwindow` also comes to the front when the screen is locked.
            let locks: [(String, WorldEvent)] = [("com.apple.screenIsLocked", .away(.locked)), ("com.apple.screenIsUnlocked", .back(.locked))]
            tasks += locks.map { name, event in
                Task {
                    for await _ in DistributedNotificationCenter.default().notifications(named: .init(name)).map({ _ in }) { continuation.yield(event) }
                }
            }
            tasks.append(Task {
                let apps = NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didActivateApplicationNotification).map { note in
                    (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication).flatMap(Clip.Source.init)
                }
                for await app in apps { continuation.yield(.activated(app)) }
            })
            continuation.onTermination = { [tasks] _ in for task in tasks { task.cancel() } }
        }
    }

    func openPrivacySettings() {
        let page = "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard"
        if let url = URL(string: page) { NSWorkspace.shared.open(url) }
    }
}
#endif
