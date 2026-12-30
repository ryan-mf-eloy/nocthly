import AppKit
import AssistantFeature
import CaptureFeature
import ConnectionsFeature
import HomeFeature
import MeetingsFeature
import NocthlyCore
import NocthlyDesign
import NocthlyNotch
import NotesFeature
import SettingsFeature
import SwiftUI

// Renders every scene to <output>/<language>/<name>.png. Usage: nocthly-snapshots <output> [name filter]

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "artifacts/snapshots")
let filter = CommandLine.arguments.dropFirst(2).first

NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.appearance = NSAppearance(named: .darkAqua)

func allScenes() -> [SnapshotScene] {
    DesignScenes.all() + NotchScenes.all() + HomeScenes.all() + AssistantScenes.all() + MeetingsScenes.all() + NotesScenes.all()
        + CaptureScenes.all() + ConnectionsScenes.all() + SettingsScenes.all()
}

func render(_ scene: SnapshotScene, to url: URL) async throws {
    let margin: CGFloat = 24
    let frame = CGRect(x: -10_000, y: -10_000, width: scene.size.width + 2 * margin, height: scene.size.height + margin)
    let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: scene.view
        .frame(width: scene.size.width, height: scene.size.height)
        .background(NotchShape(topRadius: 18, bottomRadius: 30).fill(.black).padding(.horizontal, -18))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(LinearGradient(colors: [.purple, .indigo], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark))
    host.frame = CGRect(origin: .zero, size: frame.size)
    window.contentView = host
    window.orderFrontRegardless()
    // Lets `.task` modifiers load their data and entrance animations settle.
    try await Task.sleep(for: .milliseconds(700))
    host.layoutSubtreeIfNeeded()
    defer { window.close() }
    guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
    host.cacheDisplay(in: host.bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: url)
}

Task { @MainActor in
    var failures = 0
    for language in AppLanguage.allCases {
        AppLanguage.current = language
        let folder = output.appending(path: language.rawValue)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for scene in allScenes() where filter.map({ scene.name.contains($0) }) ?? true {
            do {
                try await render(scene, to: folder.appending(path: "\(scene.name).png"))
                print("rendered \(language.rawValue)/\(scene.name)")
            } catch {
                failures += 1
                print("FAILED \(language.rawValue)/\(scene.name): \(error)")
            }
        }
    }
    exit(failures == 0 ? 0 : 1)
}
NSApplication.shared.run()
