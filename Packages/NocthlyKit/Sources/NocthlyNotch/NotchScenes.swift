import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The notch in each phase over a fake desktop, with sample content in the places the app fills.
public enum NotchScenes {
    public static func all() -> [SnapshotScene] {
        let meeting = LiveActivity.meeting(id: UUID(), startedAt: .now)
        let recording = LiveActivity.recording(startedAt: .now)
        let notice = Peek(
            symbol: "video.fill",
            title: L("Reunião detectada", "Meeting detected"),
            message: L("Quer que eu acompanhe e anote?", "Should I follow along and take notes?"),
            actions: [
                Peek.Action(id: "start", title: L("Acompanhar", "Follow"), isPrimary: true),
                Peek.Action(id: "skip", title: L("Agora não", "Not now")),
            ],
            duration: nil
        )
        let reminder = Peek(symbol: "bell.fill", title: L("Resumo pronto", "Summary ready"))
        return [
            scene("notch-disguised", .disguised, height: 120),
            scene("notch-disguised-external", .disguised, isPhysical: false, height: 120),
            scene("notch-compact-meeting", .compact(meeting), height: 120),
            scene("notch-compact-recording-external", .compact(recording), isPhysical: false, height: 120),
            scene("notch-peek", .peek(notice), height: 240),
            scene("notch-peek-short", .peek(reminder), isPhysical: false, height: 160),
            scene("notch-expanded-home", .expanded(.home), height: 340),
            scene("notch-expanded-meetings", .expanded(.meetings(meeting: nil)), height: 590),
            scene("notch-expanded-external", .expanded(.home), isPhysical: false, height: 340),
            scene("notch-expanded-onboarding", .expanded(.onboarding), height: 340),
        ] + GuideScenes.all()
    }

    private static func scene(
        _ name: String, _ phase: NotchPhase, isPhysical: Bool = true, height: CGFloat
    ) -> SnapshotScene {
        let notch = isPhysical ? sampleNotch : CGSize(width: NotchGeometry.virtualWidth, height: 24)
        return scene(name, phase, notch: notch, isPhysical: isPhysical, height: height, slots: sampleSlots(notch: notch))
    }

    /// The camera housing of a 14-inch MacBook Pro.
    public static let sampleNotch = CGSize(width: 185, height: 32)

    /// The notch at rest in one phase, over a fake desktop.
    /// - Parameter model: of real screens, which ask it for the height of what they show.
    public static func scene(
        _ name: String, _ phase: NotchPhase, notch: CGSize = sampleNotch, isPhysical: Bool = true, height: CGFloat,
        model: NotchModel? = nil, slots: NotchSlots
    ) -> SnapshotScene {
        let size = CGSize(width: NotchLayout.canvas.width, height: height)
        let presentation = NotchPresentation(phase: phase, notchSize: notch, hasPhysicalNotch: isPhysical)
        // The part of the window layer, which is not here.
        model?.onFit = { [weak model] in _ = presentation.fit(model?.panelHeight) }
        return SnapshotScene(name, size: size) {
            ZStack(alignment: .top) {
                SampleDesktop(menuBarHeight: notch.height, notch: isPhysical ? notch : nil)
                NotchContainer(presentation: presentation, slots: slots)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipped()
        }
    }

    private static func sampleSlots(notch: CGSize) -> NotchSlots {
        NotchSlots(
            background: { _ in Color.black },
            expanded: { SamplePanel(route: $0, notch: notch) },
            navigation: { SampleNavigation(current: $0.tab) },
            compactLeading: { activity in
                if case .recording = activity {
                    Circle().fill(.red).frame(width: 9, height: 9)
                } else {
                    FaceView().foregroundStyle(.white).frame(height: 14)
                }
            },
            compactTrailing: { _ in
                Text(verbatim: "12:04").font(.system(size: 12, weight: .medium).monospacedDigit())
            },
            peek: { SamplePeek(peek: $0) }
        )
    }
}

struct SampleDesktop: View {
    let menuBarHeight: CGFloat
    /// Drawn under the app, as the hardware would be, to show that nothing sticks out of it.
    let notch: CGSize?

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.42, green: 0.55, blue: 0.86), Color(red: 0.86, green: 0.60, blue: 0.62)],
                startPoint: .top, endPoint: .bottom
            )
            Color.white.opacity(0.35).frame(height: menuBarHeight)
            if let notch {
                UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)
                    .fill(.black)
                    .frame(width: notch.width, height: notch.height)
            }
        }
    }
}

private struct SamplePanel: View {
    let route: NotchRoute
    let notch: CGSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.system(size: 15, weight: .semibold))
                Spacer()
                Image(systemName: "pin").foregroundStyle(.white.opacity(0.62))
            }
            .frame(height: notch.height)
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.07))
                }
            }
        }
        .padding([.horizontal, .bottom], 20)
        .foregroundStyle(.white)
    }

    private var title: String {
        switch route.tab {
        case .home: L("Início", "Home")
        case .meetings: L("Reuniões", "Meetings")
        case nil: L("Bem-vindo", "Welcome")
        default: "Nocthly"
        }
    }
}

private struct SampleNavigation: View {
    let current: NotchRoute.Tab?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(NotchRoute.Tab.allCases, id: \.self) { tab in
                Image(systemName: symbol(for: tab))
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 32, height: 28)
                    .background(.white.opacity(tab == current ? 0.13 : 0), in: .capsule)
                    .foregroundStyle(.white.opacity(tab == current ? 1 : 0.62))
            }
        }
        .padding(4)
        .background(.black, in: .capsule)
    }

    private func symbol(for tab: NotchRoute.Tab) -> String {
        switch tab {
        case .home: "house"
        case .assistant: "sparkles"
        case .meetings: "waveform"
        case .notes: "note.text"
        case .captures: "camera.viewfinder"
        case .clipboard: "doc.on.clipboard"
        case .connections: "puzzlepiece.extension"
        case .settings: "gearshape"
        }
    }
}

private struct SamplePeek: View {
    let peek: Peek

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: peek.symbol).font(.system(size: 16))
                VStack(alignment: .leading, spacing: 2) {
                    Text(peek.title).font(.system(size: 13, weight: .semibold))
                    if !peek.message.isEmpty {
                        Text(peek.message).font(.system(size: 12)).foregroundStyle(.white.opacity(0.62))
                    }
                }
                Spacer(minLength: 0)
            }
            if !peek.actions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(peek.actions) { action in
                        Text(action.title)
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .background(.white.opacity(action.isPrimary ? 1 : 0.13), in: .capsule)
                            .foregroundStyle(action.isPrimary ? .black : .white)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(maxHeight: .infinity)
        .foregroundStyle(.white)
    }
}
