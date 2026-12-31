// Help for ci-capture.sh.
//   ci-screen backdrop                      fills the screen with something to see through, until killed
//   ci-screen compare <a.png> <b.png>       prints how many pixels differ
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

switch CommandLine.arguments.dropFirst().first {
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
    let clock = first.width * 6 / 10, menuBar = 40
    var different = 0
    for y in 0..<first.height {
        for x in 0..<first.width where !(y < menuBar && x > clock) {
            let index = (y * first.width + x) * 4
            if (0..<3).contains(where: { abs(Int(first.bytes[index + $0]) - Int(second.bytes[index + $0])) > 6 }) { different += 1 }
        }
    }
    print(different)
default:
    print("usage: ci-screen backdrop | compare <a> <b>")
    exit(64)
}
