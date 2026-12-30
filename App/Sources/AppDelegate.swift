import AppKit
import NocthlyCore
import NocthlyDesign
import NocthlyNotch
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: NotchPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NSScreen.main else { return }
        let geometry = NotchGeometry.resolve(ScreenMetrics(screen: screen))
        let visible = CommandLine.arguments.contains("--visible-to-capture")
        let panel = NotchPanel(
            frame: geometry.canvasFrame(size: CGSize(width: 860, height: 680)),
            hiddenFromCapture: !visible
        )
        panel.contentView = NSHostingView(rootView: SpikeView(notch: geometry.size))
        panel.orderFrontRegardless()
        self.panel = panel
        let scale = screen.backingScaleFactor
        FileHandle.standardError.write(Data("screen=\(screen.frame) scale=\(scale) notch=\(geometry) sharing=\(panel.sharingType.rawValue) windowNumber=\(panel.windowNumber)\n".utf8))
    }
}

struct SpikeView: View {
    let notch: CGSize
    @State private var expanded = false

    var body: some View {
        NotchShape(topRadius: expanded ? 18 : 6, bottomRadius: expanded ? 30 : 12)
            .fill(.black)
            .overlay {
                FaceView()
                    .foregroundStyle(.white)
                    .frame(height: 66)
                    .opacity(expanded ? 1 : 0)
            }
            .frame(width: expanded ? 640 : notch.width, height: expanded ? 220 : notch.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { expanded.toggle() }
                }
            }
    }
}
