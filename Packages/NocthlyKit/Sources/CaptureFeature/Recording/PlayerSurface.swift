import AppKit
import AVFoundation
import SwiftUI

/// The bare picture of a player. AVKit's own view brings menus and popovers, which are windows.
struct PlayerSurface: NSViewRepresentable {
    let player: AVPlayer?

    func makeNSView(context: Context) -> PlayerSurfaceView { PlayerSurfaceView() }
    func updateNSView(_ view: PlayerSurfaceView, context: Context) { view.show(player) }
    static func dismantleNSView(_ view: PlayerSurfaceView, coordinator: Void) { view.show(nil) }
}

final class PlayerSurfaceView: NSView {
    private let playerLayer = AVPlayerLayer()

    init() {
        super.init(frame: .zero)
        playerLayer.videoGravity = .resizeAspect
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func makeBackingLayer() -> CALayer { playerLayer }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ player: AVPlayer?) {
        if playerLayer.player !== player { playerLayer.player = player }
    }
}
