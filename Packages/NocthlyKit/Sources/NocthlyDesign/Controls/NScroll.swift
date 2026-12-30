import Observation
import SwiftUI

/// Where a scroll view is, along its axis.
nonisolated struct ScrollMetrics: Hashable, Sendable {
    var offset: CGFloat = 0
    var content: CGFloat = 0
    var container: CGFloat = 0

    init(offset: CGFloat = 0, content: CGFloat = 0, container: CGFloat = 0) {
        self.offset = offset
        self.content = content
        self.container = container
    }

    init(_ geometry: ScrollGeometry, axis: Axis) {
        switch axis {
        case .vertical:
            self.init(
                offset: geometry.contentOffset.y + geometry.contentInsets.top,
                content: geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom,
                container: geometry.containerSize.height
            )
        case .horizontal:
            self.init(
                offset: geometry.contentOffset.x + geometry.contentInsets.leading,
                content: geometry.contentSize.width + geometry.contentInsets.leading + geometry.contentInsets.trailing,
                container: geometry.containerSize.width
            )
        }
    }

    var overflow: CGFloat { max(content - container, 0) }

    /// 0 at the very start, 1 once `length` points are hidden before the visible part.
    func startFade(length: CGFloat) -> Double { Self.fade(hidden: offset, length: length) }
    func endFade(length: CGFloat) -> Double { Self.fade(hidden: overflow - offset, length: length) }

    /// Position and length of the indicator, or `nil` when everything fits.
    var thumb: (position: CGFloat, length: CGFloat)? {
        guard overflow > 1, container > 0 else { return nil }
        let length = min(max(container * container / content, 24), container)
        let progress = min(max(offset / overflow, 0), 1)
        return (progress * (container - length), length)
    }

    private static func fade(hidden: CGFloat, length: CGFloat) -> Double {
        length > 0 ? min(max(Double(hidden / length), 0), 1) : 0
    }
}

/// A scroll view whose content melts at the edges, with a thin indicator that shows while it moves.
///
/// `ScrollViewReader`, `defaultScrollAnchor` and the other scroll modifiers work around it as usual.
public struct NScroll<Content: View>: View {
    private let axis: Axis
    private let fade: CGFloat
    private let showsIndicator: Bool
    private let position: Binding<ScrollPosition>?
    private let content: Content
    @State private var model = ScrollModel()

    /// - Parameters:
    ///   - fade: length of the soft edge; 0 for a hard edge.
    ///   - position: reads and moves the scroll position.
    public init(
        _ axis: Axis = .vertical, fade: CGFloat = 20, showsIndicator: Bool = true,
        position: Binding<ScrollPosition>? = nil, @ViewBuilder content: () -> Content
    ) {
        self.axis = axis
        self.fade = fade
        self.showsIndicator = showsIndicator
        self.position = position
        self.content = content()
    }

    public var body: some View {
        scroll
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize, axes: axis == .vertical ? .vertical : .horizontal)
            .onScrollGeometryChange(for: ScrollMetrics.self) { [axis] geometry in
                ScrollMetrics(geometry, axis: axis)
            } action: { _, metrics in
                model.update(metrics)
            }
            .mask { EdgeMask(model: model, axis: axis, length: fade) }
            .overlay(alignment: axis == .vertical ? .topTrailing : .bottomLeading) {
                if showsIndicator { ScrollThumb(model: model, axis: axis) }
            }
            .onHover { model.hover($0) }
    }

    @ViewBuilder
    private var scroll: some View {
        let view = ScrollView(axis == .vertical ? .vertical : .horizontal) { content }
        if let position { view.scrollPosition(position) } else { view }
    }
}

@Observable
private final class ScrollModel {
    private(set) var metrics = ScrollMetrics()
    private(set) var isIndicatorVisible = false
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    func update(_ new: ScrollMetrics) {
        let moved = new.offset != metrics.offset && metrics.container > 0
        metrics = new
        if moved { flash() }
    }

    /// A glimpse of the indicator when the pointer arrives.
    func hover(_ hovering: Bool) {
        if hovering { flash() }
    }

    private func flash() {
        if !isIndicatorVisible { isIndicatorVisible = true }
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.isIndicatorVisible = false
        }
    }
}

// Separate views, so scrolling redraws them and not the content.

private struct EdgeMask: View {
    let model: ScrollModel
    let axis: Axis
    let length: CGFloat

    var body: some View {
        let metrics = model.metrics
        let edge = metrics.container > 0 ? min(length / metrics.container, 0.5) : 0
        LinearGradient(
            stops: [
                .init(color: .black.opacity(1 - metrics.startFade(length: length)), location: 0),
                .init(color: .black, location: edge),
                .init(color: .black, location: 1 - edge),
                .init(color: .black.opacity(1 - metrics.endFade(length: length)), location: 1),
            ],
            startPoint: axis == .vertical ? .top : .leading,
            endPoint: axis == .vertical ? .bottom : .trailing
        )
    }
}

private struct ScrollThumb: View {
    let model: ScrollModel
    let axis: Axis

    var body: some View {
        if let thumb = model.metrics.thumb {
            let isVertical = axis == .vertical
            Capsule()
                .fill(NTheme.textPrimary.opacity(0.32))
                .frame(width: isVertical ? 3 : thumb.length, height: isVertical ? thumb.length : 3)
                .offset(x: isVertical ? -2 : thumb.position, y: isVertical ? thumb.position : -2)
                .opacity(model.isIndicatorVisible ? 1 : 0)
                .animation(NMotion.fade, value: model.isIndicatorVisible)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
