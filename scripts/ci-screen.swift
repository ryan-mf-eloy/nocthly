// Help for the scripts that take pictures on the runner.
//   ci-screen backdrop                      fills the screen with something to see through, until killed
//   ci-screen compare <a.png> <b.png>       prints how many pixels differ
//   ci-screen scale <1|2>                   changes the display to that many pixels per point, when it can
//   ci-screen windows <pid> <level>         lists the windows of a program on screen. Fails when a capture may show one of
//                                           them, or when none has that level
//   ci-screen pull <points> <seconds>       two fingers down over the notch, held that long before they leave
//   ci-screen wander <seconds>              moves the pointer over the notch, 100 times per second
import AppKit
import SwiftUI

struct Backdrop: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            MeshGradient(
                width: 3, height: 3,
                points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.6, 0.4], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
                colors: [.orange, .pink, .purple, .yellow, .mint, .blue, .teal, .cyan, .indigo]
            )
            VStack(alignment: .leading, spacing: 14) {
                ForEach(0..<24, id: \.self) { line in
                    Text("Linha \(line + 1) do aplicativo que está por trás do painel, para ver o desfoque funcionar.")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                }
            }
            .padding(.top, 60)
            .padding(.leading, 40)
        }
        .ignoresSafeArea()
    }
}

func pixels(_ path: String) -> (width: Int, height: Int, bytes: [UInt8])? {
    guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let isDrawn = bytes.withUnsafeMutableBytes { buffer in
        guard let context = CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return true
    }
    return isDrawn ? (image.width, image.height, bytes) : nil
}

/// The panel needs 900 × 700 points. The mode stays after this program ends, until the session does.
func setScale(_ scale: Int) -> Bool {
    let display = CGMainDisplayID()
    let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
    let modes = (CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] ?? [])
        .filter { $0.width >= 900 && $0.height >= 700 && $0.pixelWidth == $0.width * scale }
    guard let mode = modes.min(by: { $0.width * $0.height < $1.width * $1.height }) else { return false }
    var configuration: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration,
          CGConfigureDisplayWithDisplayMode(configuration, display, mode, nil) == .success,
          CGCompleteDisplayConfiguration(configuration, .forSession) == .success else { return false }
    print("display: \(mode.width) × \(mode.height) at \(scale)x")
    return true
}

/// The middle of the menu bar, where the notch is or would be. From the top left, y down.
let notch = CGPoint(x: CGDisplayBounds(CGMainDisplayID()).midX, y: CGDisplayBounds(CGMainDisplayID()).minY + 12)

func movePointer(to point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cgSessionEventTap)
}

/// What a trackpad sends. `down` is where the fingers go, whatever this Mac takes for natural.
func moveFingers(_ phase: CGScrollPhase, down: Int32 = 0) {
    func event(_ delta: Int32) -> CGEvent? {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0)
        event?.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        event?.location = notch
        return event
    }
    let natural = event(down)
    let isNatural = natural.flatMap(NSEvent.init(cgEvent:))?.isDirectionInvertedFromDevice == true
    (isNatural ? natural : event(-down))?.post(tap: .cgSessionEventTap)
}

/// Only a program with the Accessibility permission may send events, as those of the runner do.
func needsToSendEvents() {
    guard !CGPreflightPostEventAccess() else { return }
    print("macOS does not let this program send events")
    exit(3)
}

switch CommandLine.arguments.dropFirst().first {
case "scale":
    guard let scale = CommandLine.arguments.dropFirst(2).first.flatMap(Int.init) else { exit(64) }
    if !setScale(scale) {
        let modes = CGDisplayCopyAllDisplayModes(CGMainDisplayID(), [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary)
        print("no mode at \(scale)x among", (modes as? [CGDisplayMode] ?? []).map { "\($0.width)x\($0.height)@\($0.pixelWidth / max($0.width, 1))" })
    }
    // Lets the windows of the system settle in the new size.
    Thread.sleep(forTimeInterval: 1)
case "backdrop":
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let screen = NSScreen.screens[0].frame
    let window = NSWindow(contentRect: screen, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = NSHostingView(rootView: Backdrop())
    window.orderFrontRegardless()
    app.run()
case "compare":
    let files = Array(CommandLine.arguments.dropFirst(2))
    guard files.count == 2, let first = pixels(files[0]), let second = pixels(files[1]),
          first.width == second.width, first.height == second.height else { print("unreadable"); exit(2) }
    // The clock and other parts of the menu bar change by themselves at the right end.
    let clock = first.width * 6 / 10, menuBar = first.width > 1_800 ? 80 : 40
    var different = 0
    for y in 0..<first.height {
        for x in 0..<first.width where !(y < menuBar && x > clock) {
            let index = (y * first.width + x) * 4
            if (0..<3).contains(where: { abs(Int(first.bytes[index + $0]) - Int(second.bytes[index + $0])) > 6 }) { different += 1 }
        }
    }
    print(different)
case "windows":
    let numbers = CommandLine.arguments.dropFirst(2).compactMap { Int($0) }
    guard numbers.count == 2 else { exit(64) }
    let all = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    var isShown = false, hasLevel = false
    for window in all where window[kCGWindowOwnerPID as String] as? Int == numbers[0] {
        let level = window[kCGWindowLayer as String] as? Int ?? 0, sharing = window[kCGWindowSharingState as String] as? Int
        let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
        let verdict = switch sharing {
        case 0?: "hidden from captures"
        case nil: "macOS does not say whether captures show it"
        default: "captures may show it"
        }
        print("window at level \(level), \(bounds["Width"] ?? 0) × \(bounds["Height"] ?? 0) points: \(verdict)")
        if let sharing, sharing != 0 { isShown = true }
        if level == numbers[1] { hasLevel = true }
    }
    exit(isShown || !hasLevel ? 1 : 0)
case "pull":
    let numbers = CommandLine.arguments.dropFirst(2).compactMap(Double.init)
    guard numbers.count == 2 else { exit(64) }
    needsToSendEvents()
    let before = CGEvent(source: nil)?.location
    movePointer(to: notch)
    Thread.sleep(forTimeInterval: 0.5)
    moveFingers(.began, down: 3)
    for _ in 0..<Int(numbers[0] / 3) {
        Thread.sleep(forTimeInterval: 0.008)
        moveFingers(.changed, down: 3)
    }
    Thread.sleep(forTimeInterval: numbers[1])
    moveFingers(.ended)
    Thread.sleep(forTimeInterval: 0.3)
    if let before { movePointer(to: before) }
case "wander":
    guard let seconds = CommandLine.arguments.dropFirst(2).first.flatMap(Double.init) else { exit(64) }
    needsToSendEvents()
    for step in 0..<Int(seconds * 100) {
        movePointer(to: CGPoint(x: notch.x + 40 * sin(Double(step) / 9), y: notch.y + 6 * cos(Double(step) / 7)))
        Thread.sleep(forTimeInterval: 0.01)
    }
default:
    print("usage: ci-screen backdrop | compare <a> <b> | scale <1|2> | windows <pid> <level> | pull <points> <seconds> | wander <seconds>")
    exit(64)
}
