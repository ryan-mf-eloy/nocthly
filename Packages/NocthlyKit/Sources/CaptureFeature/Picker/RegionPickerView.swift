import AppKit
import CoreGraphics
import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The overlay of one display: everything goes dark except what will be captured.
///
/// The layers are plain shapes that only move, so following the pointer costs the compositor a few rectangles
/// and never a full redraw.
struct RegionPickerView: View {
    let model: RegionPickerModel
    let display: CaptureDisplay

    var body: some View {
        ZStack(alignment: .topLeading) {
            PickerSurface(model: model, display: display)
            Group {
                PickerShade(model: model, display: display)
                PickerOutline(model: model, display: display)
                PickerAim(model: model, display: display)
                PickerLabel(model: model, display: display)
                PickerMoment(model: model, display: display)
            }
            .allowsHitTesting(false)
            PickerBarPlace(model: model, display: display)
        }
        .frame(width: display.frame.width, height: display.frame.height, alignment: .topLeading)
        .ignoresSafeArea()
    }
}

extension View {
    /// Places a view at a rectangle of the overlay.
    fileprivate func placed(at rect: CGRect) -> some View {
        frame(width: max(0, rect.width), height: max(0, rect.height)).offset(x: rect.minX, y: rect.minY)
    }
}

// MARK: - Shade

private struct PickerShade: View {
    let model: RegionPickerModel
    let display: CaptureDisplay
    @State private var isShown = false

    var body: some View {
        let hole = model.bright(on: display).map { PickerLayout.crisp($0, scale: display.scale) }
        let parts = PickerLayout.shade(around: hole, in: display.frame.size)
        ZStack(alignment: .topLeading) {
            ForEach(0..<4) { index in
                Rectangle().fill(.black.opacity(0.46)).placed(at: parts[index])
            }
        }
        .opacity(isShown ? 1 : 0)
        .nAnimation(.control, value: model.mode == .area ? nil : hole)
        .onAppear { withAnimation(.easeOut(duration: 0.14)) { isShown = true } }
    }
}

// MARK: - Outline

private struct PickerOutline: View {
    let model: RegionPickerModel
    let display: CaptureDisplay

    var body: some View {
        if let rect = model.bright(on: display).map({ PickerLayout.crisp($0, scale: display.scale) }), rect.width > 0, rect.height > 0 {
            switch model.mode {
            case .area: area(rect)
            case .window, .screen: whole(rect)
            }
        }
    }

    private func area(_ rect: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            PickerFrame().placed(at: rect.insetBy(dx: -1, dy: -1))
            if model.showsGrips {
                ForEach(RectHandle.allCases, id: \.self) { handle in
                    let point = handle.position(in: rect)
                    Circle()
                        .fill(NTheme.textPrimary)
                        .overlay { Circle().strokeBorder(.black.opacity(0.35), lineWidth: NTheme.hairline) }
                        .placed(at: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9))
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
        }
        .nAnimation(.press, value: model.showsGrips)
    }

    private func whole(_ rect: CGRect) -> some View {
        PickerFrame(radius: model.mode == .window ? 10 : 0).placed(at: rect).nAnimation(.control, value: rect)
    }
}

/// A thin white line with a dark one around it, which stay visible over anything.
private struct PickerFrame: View {
    var radius: CGFloat = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.inset(by: -1).strokeBorder(.black.opacity(0.35))
            shape.strokeBorder(NTheme.textPrimary)
        }
    }
}

// MARK: - Aim

/// Guides across the display, the pixels under the pointer and, while an area is drawn, its size.
private struct PickerAim: View {
    let model: RegionPickerModel
    let display: CaptureDisplay
    private static let side: CGFloat = 119

    var body: some View {
        if model.isAiming(on: display) {
            let pointer = display.local(model.selection.pointer)
            ZStack(alignment: .topLeading) {
                if model.selection.rect == nil { guides(pointer) }
                beside(pointer)
            }
        }
    }

    private func guides(_ pointer: CGPoint) -> some View {
        let line = 1 / max(display.scale, 1)
        let x = (pointer.x * display.scale).rounded(.down) / display.scale
        let y = (pointer.y * display.scale).rounded(.down) / display.scale
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.4)).placed(at: CGRect(x: 0, y: y, width: display.frame.width, height: line))
            Rectangle().fill(.white.opacity(0.4)).placed(at: CGRect(x: x, y: 0, width: line, height: display.frame.height))
        }
    }

    private func beside(_ pointer: CGPoint) -> some View {
        let digits = model.resultSize(on: display).map(CaptureText.size)
        let hasStill = model.stills[display.id] != nil
        let size = CGSize(width: Self.side, height: (hasStill ? Self.side : 0) + (digits == nil ? 0 : 28))
        return VStack(spacing: 6) {
            if hasStill { magnifier.frame(width: Self.side, height: Self.side) }
            if let digits { PickerDigits(text: digits) }
        }
        .placed(at: PickerLayout.magnifier(size, at: pointer, in: display.frame.size))
    }

    @ViewBuilder private var magnifier: some View {
        if let still = model.stills[display.id],
           let area = model.selection.magnifierArea(radius: RegionPickerModel.magnifierRadius),
           let part = PickerLayout.magnified(area, of: still.pixelSize, side: Self.side),
           let pixels = still.image.cropping(to: part.source) {
            let pixel = Self.side / area.width
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.black)
                Image(decorative: pixels, scale: 1).resizable().interpolation(.none).placed(at: part.target)
                Rectangle().strokeBorder(.black.opacity(0.6), lineWidth: 2).placed(at: center(pixel).insetBy(dx: -1, dy: -1))
                Rectangle().strokeBorder(.white, lineWidth: 1).placed(at: center(pixel))
            }
            .frame(width: Self.side, height: Self.side, alignment: .topLeading)
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(NTheme.textPrimary.opacity(0.9)) }
            .overlay { Circle().inset(by: -1).strokeBorder(.black.opacity(0.35)) }
        }
    }

    private func center(_ pixel: CGFloat) -> CGRect {
        let start = pixel * CGFloat(RegionPickerModel.magnifierRadius)
        return CGRect(x: start, y: start, width: pixel, height: pixel)
    }
}

// MARK: - Label

private struct PickerDigits: View {
    let text: String

    var body: some View {
        Text(text)
            .font(NTheme.Fonts.number(11.5))
            .foregroundStyle(NTheme.textPrimary)
            .lineLimit(1)
            .padding(.horizontal, NTheme.Space.s)
            .frame(height: 22)
            .background(NTheme.panel.opacity(0.72), in: Capsule())
            .fixedSize()
    }
}

/// The size of a finished area, or which window it is.
private struct PickerLabel: View {
    let model: RegionPickerModel
    let display: CaptureDisplay

    var body: some View {
        if model.step == .choosing, let rect = model.bright(on: display), let size = model.resultSize(on: display) {
            switch model.mode {
            case .area:
                // While it is drawn the size goes with the pointer.
                if !model.isAiming(on: display) {
                    PickerDigits(text: CaptureText.size(size))
                        .placed(at: PickerLayout.label(CGSize(width: 120, height: 22), for: rect, in: display.frame.size, avoiding: bar))
                }
            case .window:
                if let window = model.selection.highlightedWindow {
                    WindowName(window: window, size: CaptureText.size(size))
                        .placed(at: rect)
                        .id(window.id)
                        .transition(.opacity)
                        .nAnimation(.control, value: window.id)
                }
            case .screen:
                // A whole screen needs no name, and its size is known.
                EmptyView()
            }
        }
    }

    private var bar: CGRect? {
        guard model.activeDisplay == display.id, model.showsBar else { return nil }
        let edge = PickerLayout.barEdge(avoiding: model.selection.localRect(on: display), in: display.frame.size)
        return PickerLayout.barRect(edge, in: display.frame.size)
    }
}

private struct WindowName: View {
    let window: CapturableWindow
    let size: String

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            if let icon = Self.icon(of: window.bundleID) {
                Image(nsImage: icon).resizable().frame(width: 20, height: 20)
            }
            Text(window.appName).nText(.label, NTheme.textPrimary).lineLimit(1)
            Text(size).font(NTheme.Fonts.number(11.5)).foregroundStyle(NTheme.textSecondary).lineLimit(1)
        }
        .padding(.leading, NTheme.Space.s)
        .padding(.trailing, NTheme.Space.m)
        .frame(height: 32)
        .background(NTheme.panel.opacity(0.78), in: Capsule())
        .frame(maxWidth: 300)
        .fixedSize(horizontal: true, vertical: true)
    }

    private static func icon(of bundleID: String) -> NSImage? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.icon
    }
}

// MARK: - Countdown and flash

private struct PickerMoment: View {
    let model: RegionPickerModel
    let display: CaptureDisplay

    var body: some View {
        if let rect = model.bright(on: display) {
            switch model.step {
            case .choosing: EmptyView()
            case .countdown(let second, _): countdown(second, in: rect)
            case .flash: PickerFlash().placed(at: rect)
            }
        }
    }

    /// The digit alone, over the area made a little darker so that it can be read on anything.
    private func countdown(_ second: Int, in rect: CGRect) -> some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.34))
            Text("\(second)")
                .font(NTheme.Fonts.number(min(128, max(40, rect.height * 0.5)), weight: .regular))
                .foregroundStyle(NTheme.textPrimary)
                .contentTransition(.numericText(countsDown: true))
        }
        .placed(at: rect)
        .nAnimation(.page, value: second)
        .transition(.opacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("A gravação começa em \(second)", "Recording starts in \(second)"))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Says that the picture was taken, without a sound.
private struct PickerFlash: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var hasFaded = false

    var body: some View {
        Rectangle()
            .fill(.white.opacity(hasFaded ? 0 : reduceMotion ? 0.25 : 0.7))
            .onAppear { withAnimation(.easeOut(duration: 0.2)) { hasFaded = true } }
    }
}

// MARK: - Bar

private struct PickerBarPlace: View {
    let model: RegionPickerModel
    let display: CaptureDisplay

    var body: some View {
        let isHere = model.activeDisplay == display.id && (model.showsBar || isCounting)
        let edge = PickerLayout.barEdge(avoiding: model.mode == .area ? model.selection.localRect(on: display) : nil, in: display.frame.size)
        VStack(spacing: PickerLayout.gap) {
            if edge == .bottom {
                Spacer(minLength: 0)
                hint
            }
            PickerBar(model: model, isHere: isHere).onHover { model.isPointerOnBar = $0 }
            if edge == .top {
                hint
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, PickerLayout.barInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(isHere ? 1 : 0)
        .allowsHitTesting(isHere)
        .accessibilityHidden(!isHere)
        .nAnimation(.control, value: isHere)
        .nAnimation(.control, value: edge)
    }

    private var isCounting: Bool { if case .countdown = model.step { true } else { false } }

    @ViewBuilder private var hint: some View {
        if model.showsHints, model.step == .choosing { PickerHint(model: model).allowsHitTesting(false) }
    }
}
