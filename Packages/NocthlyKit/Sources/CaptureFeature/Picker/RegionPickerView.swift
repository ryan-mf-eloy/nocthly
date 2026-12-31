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
            // Light and dark together stay visible over anything.
            Rectangle().strokeBorder(.black.opacity(0.5)).placed(at: rect.insetBy(dx: -2, dy: -2))
            Rectangle().strokeBorder(.white).placed(at: rect.insetBy(dx: -1, dy: -1))
            if model.showsGrips {
                ForEach(RectHandle.allCases, id: \.self) { handle in
                    let point = handle.position(in: rect)
                    Circle()
                        .fill(.white)
                        .overlay { Circle().strokeBorder(.black.opacity(0.35)) }
                        .placed(at: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10))
                }
            }
        }
    }

    private func whole(_ rect: CGRect) -> some View {
        let shape = RoundedRectangle(cornerRadius: model.mode == .window ? 10 : 0, style: .continuous)
        return shape
            .fill(NTheme.accent.opacity(model.step == .choosing ? 0.16 : 0))
            .overlay { shape.strokeBorder(NTheme.accent, lineWidth: 3) }
            .placed(at: rect)
            .nAnimation(.control, value: rect)
    }
}

// MARK: - Aim

/// Guides across the display and the pixels under the pointer.
private struct PickerAim: View {
    let model: RegionPickerModel
    let display: CaptureDisplay
    private static let side: CGFloat = 119

    var body: some View {
        if model.isAiming(on: display) {
            let pointer = display.local(model.selection.pointer)
            ZStack(alignment: .topLeading) {
                if model.selection.rect == nil { guides(pointer) }
                magnifier(at: pointer)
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

    @ViewBuilder private func magnifier(at pointer: CGPoint) -> some View {
        if let still = model.stills[display.id],
           let area = model.selection.magnifierArea(radius: RegionPickerModel.magnifierRadius),
           let part = PickerLayout.magnified(area, of: still.pixelSize, side: Self.side),
           let pixels = still.image.cropping(to: part.source) {
            let size = CGSize(width: Self.side, height: Self.side)
            let pixel = Self.side / area.width
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.black)
                Image(decorative: pixels, scale: 1).resizable().interpolation(.none).placed(at: part.target)
                Rectangle().strokeBorder(.black.opacity(0.6), lineWidth: 2).placed(at: center(pixel).insetBy(dx: -1, dy: -1))
                Rectangle().strokeBorder(.white, lineWidth: 1).placed(at: center(pixel))
            }
            .frame(width: Self.side, height: Self.side, alignment: .topLeading)
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2) }
            .overlay { Circle().inset(by: -1).strokeBorder(.black.opacity(0.4)) }
            .placed(at: PickerLayout.magnifier(size, at: pointer, in: display.frame.size))
        }
    }

    private func center(_ pixel: CGFloat) -> CGRect {
        let start = pixel * CGFloat(RegionPickerModel.magnifierRadius)
        return CGRect(x: start, y: start, width: pixel, height: pixel)
    }
}

// MARK: - Label

/// The size of the result, with the name of the window when there is one.
private struct PickerLabel: View {
    let model: RegionPickerModel
    let display: CaptureDisplay

    var body: some View {
        if model.step == .choosing, let rect = model.bright(on: display), let size = model.resultSize(on: display) {
            if model.mode == .area {
                Text(CaptureText.size(size))
                    .font(NTheme.Fonts.number(12))
                    .modifier(PickerChip())
                    .placed(at: PickerLayout.label(CGSize(width: 150, height: 28), for: rect, in: display.frame.size, avoiding: bar))
            } else {
                VStack(spacing: 3) {
                    if let window = model.selection.highlightedWindow {
                        Text(window.appName).font(NTheme.Fonts.title).lineLimit(1)
                        if !window.title.isEmpty, window.title != window.appName {
                            Text(window.title).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                        }
                    } else {
                        Text(L("Tela inteira", "Entire screen")).font(NTheme.Fonts.title)
                    }
                    Text(CaptureText.size(size)).font(NTheme.Fonts.number(12)).foregroundStyle(NTheme.textSecondary)
                }
                .foregroundStyle(NTheme.textPrimary)
                .padding(.horizontal, NTheme.Space.xl)
                .padding(.vertical, NTheme.Space.m)
                .background(NTheme.panel.opacity(0.82), in: RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous))
                .frame(maxWidth: 320)
                .placed(at: rect)
                .id(model.selection.highlightedWindow?.id)
                .transition(.opacity)
                .nAnimation(.control, value: model.selection.highlightedWindow?.id)
            }
        }
    }
}

extension PickerLabel {
    private var bar: CGRect? {
        guard model.activeDisplay == display.id, model.showsBar else { return nil }
        let edge = PickerLayout.barEdge(avoiding: model.selection.localRect(on: display), in: display.frame.size)
        return PickerLayout.barRect(edge, in: display.frame.size)
    }
}

private struct PickerChip: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(NTheme.textPrimary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(NTheme.panel.opacity(0.82), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.14)) }
            .fixedSize()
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
            case .countdown(let second, _): countdown(second).placed(at: rect)
            case .flash: PickerFlash().placed(at: rect)
            }
        }
    }

    private func countdown(_ second: Int) -> some View {
        VStack(spacing: NTheme.Space.m) {
            ZStack {
                Circle().fill(NTheme.panel.opacity(0.78))
                Text("\(second)")
                    .font(NTheme.Fonts.number(64, weight: .semibold))
                    .foregroundStyle(NTheme.textPrimary)
                    .contentTransition(.numericText(countsDown: true))
            }
            .frame(width: 128, height: 128)
            Text(L("Esc cancela", "Esc cancels")).font(NTheme.Fonts.caption).modifier(PickerChip())
        }
        .fixedSize()
        .nAnimation(.control, value: second)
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
        let isHere = model.activeDisplay == display.id && model.showsBar
        let edge = PickerLayout.barEdge(avoiding: model.mode == .area ? model.selection.localRect(on: display) : nil, in: display.frame.size)
        VStack(spacing: 0) {
            if edge == .bottom { Spacer(minLength: 0) }
            PickerBar(model: model)
                .onHover { model.isPointerOnBar = $0 }
                .padding(edge == .bottom ? .bottom : .top, PickerLayout.barInset)
            if edge == .top { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(isHere ? 1 : 0)
        .allowsHitTesting(isHere)
        .accessibilityHidden(!isHere)
        .nAnimation(.control, value: isHere)
        .nAnimation(.control, value: edge)
    }
}
