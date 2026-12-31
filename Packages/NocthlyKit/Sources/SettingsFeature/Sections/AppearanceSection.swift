import NocthlyCore
import NocthlyDesign
import SwiftUI

struct AppearanceSection: View {
    @Bindable var settings: SettingsStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    var body: some View {
        let appearance = settings.settings.appearance
        SettingsPage {
            NChoice(
                [NOption(.solid, L("Preto", "Black")), NOption(.gradient, L("Gradiente", "Gradient"))],
                selection: $settings.settings.appearance.background, label: SettingID.background.title
            ) { background in
                NotchPicture(background: background, translucency: appearance.translucency)
            }
            .padding(4)
            .setting(.background)
            SettingsLines {
                if appearance.background == .gradient { translucency.transition(.opacity) }
                motion
            }
        }
        .nAnimation(.control, value: appearance.background)
    }

    /// The panel itself changes while the slider moves.
    private var translucency: some View {
        SettingsRow(
            SettingID.translucency.title,
            detail: reduceTransparency ? L("Desligada pelo macOS", "Turned off by macOS") : nil
        ) {
            NSlider(value: $settings.settings.appearance.translucency, step: 0.02, label: SettingID.translucency.title).frame(width: 190)
        }
        .disabled(reduceTransparency)
        .setting(.translucency)
    }

    private var motion: some View {
        SettingsRow(SettingID.motion.title, detail: systemReduceMotion ? L("Reduzidas pelo macOS", "Reduced by macOS") : nil) {
            NSegmented(
                [NOption(false, L("Completas", "Full")), NOption(true, L("Reduzidas", "Reduced"))],
                selection: systemReduceMotion ? .constant(true) : $settings.settings.appearance.reducesMotion, label: SettingID.motion.title
            )
        }
        .disabled(systemReduceMotion)
        .setting(.motion)
    }
}

/// A small open notch over a wallpaper, drawn the way the real one would look.
private struct NotchPicture: View {
    let background: AppSettings.Appearance.Background
    let translucency: Double

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: Self.wallpaper.map(\.color), startPoint: .topLeading, endPoint: .bottomTrailing)
            panel
        }
        .frame(width: 200, height: 112)
    }

    private static let wallpaper = [
        NColorValue(red: 0.25, green: 0.28, blue: 0.5), NColorValue(red: 0.36, green: 0.27, blue: 0.48), NColorValue(red: 0.48, green: 0.23, blue: 0.36),
    ]

    private var panel: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                FaceView().frame(width: 13, height: 12).foregroundStyle(NTheme.textPrimary)
                line(width: 56, opacity: 0.6)
            }
            line(width: 82, opacity: 0.3)
            line(width: 50, opacity: 0.3)
        }
        .padding(.leading, 18)
        .padding(.top, 20)
        .frame(width: 142, height: 78, alignment: .topLeading)
        .background { LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom).clipShape(NotchShape(topRadius: 5, bottomRadius: 13)) }
    }

    private func line(width: CGFloat, opacity: Double) -> some View {
        Capsule().fill(NTheme.textPrimary.opacity(opacity)).frame(width: width, height: 3)
    }

    /// As see-through as the background of the panel is at this setting.
    private var stops: [Gradient.Stop] {
        let bottom = background == .gradient ? 0.86 - 0.46 * translucency : 1
        return [
            .init(color: NTheme.panel, location: 0.15), .init(color: NTheme.panel.opacity((1 + bottom) / 2), location: 0.58),
            .init(color: NTheme.panel.opacity(bottom), location: 1),
        ]
    }
}
