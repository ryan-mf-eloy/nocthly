import AppKit
import SwiftUI

/// Four bars that say that something is playing, in the colour of its cover.
///
/// Core Animation moves them by itself: the app does nothing while they go. They rest when the music does, and with
/// reduced motion a sign that does not move takes their place.
public struct NPlayingBars: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    private let isPlaying: Bool
    private let color: NColorValue

    public init(isPlaying: Bool, color: NColorValue) {
        self.isPlaying = isPlaying
        self.color = color
    }

    public var body: some View {
        Group {
            if reduceMotion {
                Image(systemName: isPlaying ? "waveform" : "pause.fill")
                    .font(NTheme.Fonts.symbol(isPlaying ? 13 : 10, weight: .medium))
                    .foregroundStyle(color.color)
            } else {
                MovingBars(isPlaying: isPlaying, color: color)
            }
        }
        .frame(width: PlayingRhythm.size.width, height: PlayingRhythm.size.height)
        .accessibilityHidden(true)
    }
}

/// How the bars move. Each has a time of its own, so that together they do not repeat for a long while.
nonisolated enum PlayingRhythm {
    struct Bar: Sendable {
        /// Heights as fractions of the whole, in order. It ends where it starts.
        var heights: [Double]
        var duration: TimeInterval
    }

    static let size = CGSize(width: 16, height: 13)
    static let width: CGFloat = 2.5
    /// Of a bar that rests: a dot.
    static let rest = Double(width / size.height)

    static let bars = [
        Bar(heights: [0.52, 0.86, 0.4, 0.68, 0.3, 0.52], duration: 1.32),
        Bar(heights: [0.94, 0.44, 0.78, 0.34, 1, 0.94], duration: 1.18),
        Bar(heights: [0.62, 1, 0.52, 0.9, 0.42, 0.62], duration: 1.46),
        Bar(heights: [0.38, 0.6, 0.28, 0.8, 0.46, 0.38], duration: 1.08),
    ]

    /// The middle of a bar, from the left.
    static func center(of index: Int) -> CGFloat {
        width / 2 + CGFloat(index) * (size.width - width) / CGFloat(bars.count - 1)
    }
}

private struct MovingBars: NSViewRepresentable {
    let isPlaying: Bool
    let color: NColorValue

    func makeNSView(context: Context) -> PlayingBarsView { PlayingBarsView() }
    func updateNSView(_ view: PlayingBarsView, context: Context) { view.show(isPlaying: isPlaying, color: color) }
}

final class PlayingBarsView: NSView {
    private static let movement = "movement", settling = "settling"

    private let bars: [CALayer] = PlayingRhythm.bars.map { _ in CALayer() }
    private(set) var isPlaying: Bool?
    private var color: NColorValue?

    init() {
        super.init(frame: CGRect(origin: .zero, size: PlayingRhythm.size))
        let host = CALayer()
        for (index, bar) in bars.enumerated() {
            bar.cornerRadius = PlayingRhythm.width / 2
            bar.position = CGPoint(x: PlayingRhythm.center(of: index), y: PlayingRhythm.size.height / 2)
            host.addSublayer(bar)
        }
        layer = host
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Leaving a window takes the animations away.
        if window != nil, isPlaying == true { move() }
    }

    func show(isPlaying: Bool, color: NColorValue) {
        if self.color != color {
            self.color = color
            for bar in bars { bar.backgroundColor = CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1) }
        }
        guard self.isPlaying != isPlaying else { return }
        let isFirst = self.isPlaying == nil
        self.isPlaying = isPlaying
        if isPlaying { move() } else { rest(over: isFirst ? 0 : 0.35) }
    }

    /// The heights that the layers have underneath are the ones of a still picture.
    private func move() {
        for (bar, rhythm) in zip(bars, PlayingRhythm.bars) {
            let heights = rhythm.heights.map { $0 * PlayingRhythm.size.height }
            place(bar, height: heights[0])
            bar.removeAnimation(forKey: Self.settling)
            let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
            animation.values = heights
            animation.calculationMode = .cubic
            animation.duration = rhythm.duration
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
            // Enough for something this small, for as long as an album lasts.
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
            bar.add(animation, forKey: Self.movement)
        }
    }

    private func rest(over duration: TimeInterval) {
        for bar in bars {
            let height = bar.presentation()?.bounds.height ?? bar.bounds.height
            bar.removeAnimation(forKey: Self.movement)
            place(bar, height: PlayingRhythm.rest * PlayingRhythm.size.height)
            guard duration > 0 else { continue }
            let animation = CABasicAnimation(keyPath: "bounds.size.height")
            animation.fromValue = height
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            bar.add(animation, forKey: Self.settling)
        }
    }

    private func place(_ bar: CALayer, height: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bar.bounds = CGRect(x: 0, y: 0, width: PlayingRhythm.width, height: height)
        CATransaction.commit()
    }
}
