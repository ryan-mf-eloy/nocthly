import AppKit
import NocthlyCore
import NocthlyNotch
import UniformTypeIdentifiers

/// What the screens ask of the system: links, the clipboard, file pickers, captures.
public final class ShellActions: SystemActions {
    /// Replaced by the app: a demo changes nothing on the Mac.
    public var onLaunchAtLogin: (Bool) throws -> Void = { _ in }
    public var readLaunchAtLogin: () -> Bool? = { nil }
    public var onScreenshot: () -> Void = {}
    public var onRecording: () -> Void = {}
    /// From the run loop and never from a task: while the app saves, `terminate` spins the run loop, and what waits for
    /// the main actor does not run in there if a task made the call.
    public var onQuit: () -> Void = {
        RunLoop.main.perform { MainActor.assumeIsolated { NSApplication.shared.terminate(nil) } }
    }
    /// Leaves word for the app to be opened again, right before it quits.
    public var onReopen: () -> Void = {}
    /// Around a picker, which brings the app to the front: the first remembers who was there, the second goes back to
    /// them, and to the panel if the person was writing in it.
    var willActivate: () -> Void = {}
    var didDeactivate: (_ takingKeyboard: Bool) -> Void = { _ in }

    private let notch: NotchModel
    private let factory: StealthWindowFactory
    private let probe: StealthProbe
    private weak var picker: NSOpenPanel?

    init(notch: NotchModel, factory: StealthWindowFactory, probe: StealthProbe) {
        self.notch = notch
        self.factory = factory
        self.probe = probe
    }

    public func open(_ url: URL) { NSWorkspace.shared.open(url) }

    public func copyToClipboard(_ text: String) {
        copy { $0.setString(text, forType: .string) }
    }

    public func copyImageToClipboard(_ png: Data) {
        copy { $0.setData(png, forType: .png) }
    }

    /// Says who copied: the app in front is another one, and the history of copies would name it.
    private func copy(_ write: (NSPasteboard) -> Void) {
        let board = NSPasteboard.general
        board.clearContents()
        write(board)
        if let id = Bundle.main.bundleIdentifier { board.setString(id, forType: NSPasteboard.PasteboardType("org.nspasteboard.source")) }
    }

    public func revealInFinder(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    // MARK: Pickers

    public func pickFolder(prompt: String) async -> URL? {
        await pick { panel in
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.prompt = prompt
        }
    }

    public func pickImage() async -> URL? {
        await pick { $0.allowedContentTypes = [.image] }
    }

    public func pickFile(kinds: [String]) async -> URL? {
        await pick { $0.allowedContentTypes = kinds.compactMap { UTType(filenameExtension: $0) } }
    }

    /// The only windows of the app that macOS draws. They get the same capture setting, which macOS may not honour,
    /// so the screens warn before opening one during a meeting.
    private func pick(_ configure: (NSOpenPanel) -> Void) async -> URL? {
        let panel = NSOpenPanel()
        configure(panel)
        panel.sharingType = factory.hidesFromCapture ? .none : .readOnly
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        // Clicks in the picker are outside the notch and must not close it.
        let wasPinned = notch.isPinned, wasWriting = notch.hasKeyboard
        notch.isPinned = true
        picker = panel
        defer {
            // A panel that closed meanwhile lost its pin, and the next opening starts without one.
            if notch.state.isExpanded { notch.isPinned = wasPinned }
            didDeactivate(wasWriting)
        }
        willActivate()
        NSApplication.shared.activate()
        return await panel.begin() == .OK ? panel.url : nil
    }

    /// For the panic shortcut.
    func closePicker() { picker?.cancel(nil) }

    // MARK: App

    public func beginScreenshot() { onScreenshot() }
    public func beginRecording() { onRecording() }
    public func setLaunchAtLogin(_ enabled: Bool) throws { try onLaunchAtLogin(enabled) }

    public var launchesAtLogin: Bool? { readLaunchAtLogin() }
    public func runStealthProbe() async -> StealthStatus { await probe.run() }
    public var stealthStatus: StealthStatus { probe.status }
    public func quit() { onQuit() }

    public func reopen() {
        onReopen()
        quit()
    }
}
