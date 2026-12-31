import NocthlyCore
import NocthlyDesign
import SwiftUI

struct AppearanceSection: View {
    @Bindable var settings: SettingsStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                NSectionHeader(L("Fundo", "Background")).padding(.horizontal, NTheme.Space.xs)
                HStack(spacing: NTheme.Space.m) {
                    choice(.solid, L("Preto sólido", "Solid black"))
                    choice(.gradient, L("Gradiente", "Gradient"))
                }
            }
            if settings.settings.appearance.background == .gradient { translucency.transition(.opacity) }
            SettingsGroup(L("Movimento", "Motion")) {
                NToggle(L("Reduzir movimento", "Reduce motion"), detail: motionDetail, isOn: $settings.settings.appearance.reducesMotion)
                    .settingsLine()
            }
        }
        .nAnimation(.control, value: settings.settings.appearance.background)
    }

    private var translucency: some View {
        SettingsGroup(footer: reduceTransparency
            ? L("O macOS está reduzindo a transparência, então o fundo fica sólido.", "macOS is reducing transparency, so the background stays solid.")
            : nil
        ) {
            SettingsRow(L("Translucidez", "Translucency"), detail: L("Quanto da tela aparece na parte de baixo", "How much of the screen shows at the bottom")) {
                NSlider(value: $settings.settings.appearance.translucency, step: 0.02, label: L("Translucidez", "Translucency")).frame(width: 190)
            }
        }
    }

    private var motionDetail: String {
        systemReduceMotion
            ? L("O macOS já pede menos movimento, e o Nocthly obedece.", "macOS already asks for less motion, and Nocthly follows it.")
            : L("Troca as animações por transições curtas", "Swaps the animations for short fades")
    }

    private func choice(_ background: AppSettings.Appearance.Background, _ title: String) -> some View {
        BackgroundChoice(
            background: background, title: title, translucency: settings.settings.appearance.translucency,
            isSelected: settings.settings.appearance.background == background
        ) {
            settings.settings.appearance.background = background
        }
    }
}

/// A small open notch over a wallpaper, drawn the way the real one would look.
private struct BackgroundChoice: View {
    let background: AppSettings.Appearance.Background
    let title: String
    let translucency: Double
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        SurfaceButton(isSelected: isSelected, radius: NTheme.Radius.card, action: action) { isHovered in
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    wallpaper
                    panel
                }
                .frame(height: 128)
                .clipped()
                HStack(spacing: NTheme.Space.s) {
                    Text(title).font(NTheme.Fonts.label)
                    Spacer(minLength: 0)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? NTheme.accentText : NTheme.textTertiary)
                }
                .padding(.horizontal, NTheme.Space.m)
                .frame(height: 38)
            }
            .background(isHovered ? NTheme.surfaceActive : NTheme.surface)
            .clipShape(shape)
            .overlay { shape.strokeBorder(isSelected ? NTheme.accent : NTheme.line, lineWidth: isSelected ? 1.5 : 1) }
        }
        .accessibilityLabel(title)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }

    private var wallpaper: some View {
        LinearGradient(
            colors: [Color(red: 0.16, green: 0.22, blue: 0.55), Color(red: 0.58, green: 0.36, blue: 0.74), Color(red: 0.95, green: 0.62, blue: 0.5)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }

    private var panel: some View {
        let outline = NotchShape(topRadius: 6, bottomRadius: 14)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                FaceView().frame(width: 15, height: 14).foregroundStyle(NTheme.textPrimary)
                line(width: 48, opacity: 0.8)
            }
            line(width: 118, opacity: 0.34)
            line(width: 92, opacity: 0.34)
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
        .frame(width: 184, height: 94, alignment: .topLeading)
        .background {
            LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom).clipShape(outline)
        }
    }

    private func line(width: CGFloat, opacity: Double) -> some View {
        Capsule().fill(NTheme.textPrimary.opacity(opacity)).frame(width: width, height: 4)
    }

    private var stops: [Gradient.Stop] {
        guard background == .gradient else { return [.init(color: .black, location: 0), .init(color: .black, location: 1)] }
        let bottom = 0.86 - 0.46 * translucency
        return [
            .init(color: .black, location: 0.12), .init(color: .black.opacity((1 + bottom) / 2), location: 0.56),
            .init(color: .black.opacity(bottom), location: 1),
        ]
    }
}
