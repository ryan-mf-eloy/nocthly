import AppKit
import AssistantFeature
import CaptureFeature
import ClipboardFeature
import ConnectionsFeature
import HomeFeature
import MeetingsFeature
import NocthlyAppViews
import NocthlyCore
import NocthlyDesign
import NocthlyEditor
import NocthlyNotch
import NocthlyShell
import NotesFeature
import PlayerFeature
import ProjectsFeature
import SettingsFeature
import SwiftUI

// Renders every scene to <output>/<language>/<name>.png. Usage: nocthly-snapshots <output> [names or parts of names, separated by commas]

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "artifacts/snapshots")
let filter = CommandLine.arguments.dropFirst(2).first

NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.appearance = NSAppearance(named: .darkAqua)

func allScenes() -> [SnapshotScene] {
    DesignScenes.all() + NotchScenes.all() + HomeScenes.all() + AssistantScenes.all() + MeetingsScenes.all() + NotesScenes.all()
        + CaptureScenes.all() + ConnectionsScenes.all() + SettingsScenes.all() + EditorScenes.all()
        + ClipboardScenes.all() + PlayerScenes.all() + ProjectsScenes.all()
        + AppViewScenes.all() + ShellScenes.all()
}

/// What `cacheDisplay` draws differs from the screen: no blur of what lies behind, and rough edges on some shapes.
/// The screen itself is captured when macOS allows it. Off by default, because it covers the desktop while it runs.
let usesScreen = ProcessInfo.processInfo.environment["NOCTHLY_SNAPSHOTS_ON_SCREEN"] == "1"

/// Pixels per point of what is drawn off screen, such as 2 for the pictures of the README. The virtual displays of the CI only have 1.
let scale = ProcessInfo.processInfo.environment["NOCTHLY_SNAPSHOTS_SCALE"].flatMap(Double.init)

/// How many scenes are open at once.
let batch = 6

/// Draws as if it were on a display of another density.
final class ScaledWindow: NSWindow {
    override var backingScaleFactor: CGFloat { scale ?? super.backingScaleFactor }
}

/// Leaves out what a scene draws outside of the panel, as the panel does. Not off screen: under a mask, `cacheDisplay`
/// draws grey symbols white.
struct CutToShape: ViewModifier {
    let shape: NotchShape

    func body(content: Content) -> some View {
        if scale == nil { content.mask(shape.padding(.horizontal, -18)) } else { content }
    }
}

/// Puts a scene in a window of its own, out of sight.
func open(_ scene: SnapshotScene) -> NSWindow {
    let margin: CGFloat = 24
    let size = CGSize(width: scene.size.width + 2 * margin, height: scene.size.height + margin)
    let frame = CGRect(origin: CGPoint(x: -10_000, y: -10_000), size: size)
    let window = ScaledWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.level = .screenSaver
    let shape = NotchShape(topRadius: 18, bottomRadius: 30)
    let host = NSHostingView(rootView: scene.view
        .frame(width: scene.size.width, height: scene.size.height)
        .background(shape.fill(.black).padding(.horizontal, -18))
        .modifier(CutToShape(shape: shape))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(LinearGradient(colors: [.purple, .indigo], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark))
    host.safeAreaRegions = []
    host.frame = CGRect(origin: .zero, size: size)
    window.contentView = host
    window.orderFrontRegardless()
    return window
}

func render(_ window: NSWindow, to url: URL) async throws {
    guard let host = window.contentView else { throw CocoaError(.fileWriteUnknown) }
    if usesScreen {
        let screen = NSScreen.screens.first?.frame ?? .zero
        window.setFrameOrigin(CGPoint(x: 0, y: screen.maxY - window.frame.height))
        window.orderFrontRegardless()
        // Time to be drawn there, blur included.
        try await Task.sleep(for: .milliseconds(120))
        if await captureScreen(CGRect(origin: .zero, size: window.frame.size), to: url) { return }
    }
    host.layoutSubtreeIfNeeded()
    guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
    host.cacheDisplay(in: host.bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: url)
}

/// - Parameter area: in points, from the top left of the main display.
func captureScreen(_ area: CGRect, to url: URL) async -> Bool {
    try? FileManager.default.removeItem(at: url)
    let process = Process()
    process.executableURL = URL(filePath: "/usr/sbin/screencapture")
    process.arguments = ["-x", "-R", "\(Int(area.minX)),\(Int(area.minY)),\(Int(area.width)),\(Int(area.height))", url.path]
    let status = await withCheckedContinuation { continuation in
        process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
        do { try process.run() } catch {
            process.terminationHandler = nil
            continuation.resume(returning: -1)
        }
    }
    return status == 0 && FileManager.default.fileExists(atPath: url.path)
}

Task { @MainActor in
    var failures = 0
    for language in AppLanguage.allCases {
        AppLanguage.current = language
        let folder = output.appending(path: language.rawValue)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let scenes = allScenes().filter { scene in filter.map { $0.split(separator: ",").contains { scene.name.contains($0) } } ?? true }
        // A few settle at the same time, and then have their pictures taken one by one.
        for start in stride(from: 0, to: scenes.count, by: batch) {
            let group = scenes[start..<min(start + batch, scenes.count)].map { ($0.name, open($0)) }
            // Lets `.task` modifiers load their data and entrance animations settle.
            try? await Task.sleep(for: .milliseconds(900))
            for (name, window) in group {
                do {
                    try await render(window, to: folder.appending(path: "\(name).png"))
                    print("rendered \(language.rawValue)/\(name)")
                } catch {
                    failures += 1
                    print("FAILED \(language.rawValue)/\(name): \(error)")
                }
                window.close()
            }
        }
    }
    print("finished")
    fflush(nil)
    // Not `exit`: it runs the farewells of every framework while their threads still draw, and one of them may never answer.
    _exit(failures == 0 ? 0 : 1)
}
NSApplication.shared.run()
