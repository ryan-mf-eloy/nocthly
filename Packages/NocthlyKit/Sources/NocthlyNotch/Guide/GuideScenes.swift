import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The card beside a drawing of System Settings, in each of its moments.
enum GuideScenes {
    static func all() -> [SnapshotScene] {
        [
            scene("guide-switch-off") { $0.preview = false },
            scene("guide-switch-on") { $0.preview = true },
            scene("guide-granted", isOn: true) { $0.isGranted = true },
            scene("guide-not-listed", isListed: false) { card in
                card.preview = false
                card.hint = .add
                card.path = "/Applications/Nocthly.app"
            },
            scene("guide-stale", isOn: true) { card in
                card.preview = true
                card.hint = .renew
            },
            scene("guide-system-audio", side: .left) { card in
                card.preview = false
                card.kind = .systemAudio
            },
            scene("guide-administrator", side: .below) { card in
                card.preview = false
                card.needsAdministrator = true
            },
        ]
    }

    /// As wide as the display that takes the pictures lets it be.
    private static let desktop = CGSize(width: 976, height: 560)
    private static let window = CGSize(width: 600, height: 340)

    private static func scene(
        _ name: String, side: GuideGeometry.Side = .right, isListed: Bool = true, isOn: Bool = false, prepare: (GuideCardModel) -> Void
    ) -> SnapshotScene {
        let card = GuideCardModel()
        card.isOut = true
        card.side = side
        prepare(card)
        let area = CGRect(origin: .zero, size: desktop)
        let settings = CGRect(origin: origin(side), size: window)
        let place = GuideGeometry.place(GuideCard.size, beside: settings, in: area).card
        return SnapshotScene(name, size: desktop) {
            ZStack(alignment: .topLeading) {
                SampleDesktop(menuBarHeight: 24, notch: nil)
                SampleSettings(isListed: isListed, isOn: isOn)
                    .frame(width: window.width, height: window.height)
                    .offset(x: settings.minX, y: desktop.height - settings.maxY)
                GuideCard(model: card, onCopy: { _ in }, onLater: {})
                    .offset(x: place.minX - GuideCard.margin, y: desktop.height - place.maxY - GuideCard.margin)
            }
            .frame(width: desktop.width, height: desktop.height, alignment: .topLeading)
            .clipped()
            .nocthlyEnvironment()
        }
    }

    /// Where the window leaves room only at that side.
    private static func origin(_ side: GuideGeometry.Side) -> CGPoint {
        switch side {
        case .right: CGPoint(x: 40, y: 110)
        case .left: CGPoint(x: desktop.width - window.width - 40, y: 110)
        case .below, .over: CGPoint(x: (desktop.width - window.width) / 2, y: 192)
        }
    }
}

/// Enough of System Settings to see what the card stands beside.
private struct SampleSettings: View {
    let isListed: Bool
    let isOn: Bool

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: NTheme.Space.l) {
                HStack(spacing: NTheme.Space.s) {
                    ForEach([NTheme.danger, NTheme.warning, NTheme.success], id: \.self) { Circle().fill($0).frame(width: 12, height: 12) }
                }
                ForEach([84, 108, 72, 100, 92], id: \.self) { Capsule().fill(NTheme.line).frame(width: $0, height: 8) }
            }
            .padding(NTheme.Space.l)
            .frame(width: GuideGeometry.sidebar, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(NTheme.surface)
            VStack(alignment: .leading, spacing: NTheme.Space.xl) {
                Text(L("Gravação de Áudio do Sistema e da Tela", "Screen & System Audio Recording")).nText(.title, NTheme.textPrimary)
                VStack(spacing: 0) {
                    row(L("Navegador", "Browser"), isOn: true)
                    if isListed { row("Nocthly", isOn: isOn, isNocthly: true) }
                    row("Terminal", isOn: false)
                }
                .background(NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
            }
            .padding(NTheme.Space.l)
            .padding(.top, NTheme.Space.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(NTheme.surfaceRaised)
        .clipShape(RoundedRectangle(cornerRadius: NTheme.Radius.popover, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: NTheme.Radius.popover, style: .continuous).strokeBorder(NTheme.line, lineWidth: NTheme.hairline) }
    }

    private func row(_ name: String, isOn: Bool, isNocthly: Bool = false) -> some View {
        HStack(spacing: NTheme.Space.m) {
            RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous)
                .fill(isNocthly ? NTheme.panel : NTheme.surfacePressed)
                .frame(width: 22, height: 22)
                .overlay { if isNocthly { FaceView().foregroundStyle(NTheme.textPrimary).frame(width: 13, height: 12) } }
            Text(name).nText(.body, NTheme.textPrimary)
            Spacer()
            Capsule().fill(isOn ? Color.accentColor : NTheme.surfacePressed).frame(width: 26, height: 16)
                .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(NTheme.textPrimary).frame(width: 12, height: 12).padding(2) }
        }
        .padding(.horizontal, NTheme.Space.m)
        .frame(height: 38)
        .background(isNocthly ? NTheme.surfaceActive : .clear)
    }
}
