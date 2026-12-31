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
            message: L("Quer que eu acompanhe e anote?", "Should I assist and take notes?"),
            actions: [
                Peek.Action(id: "start", title: L("Acompanhar", "Assist"), isPrimary: true),
                Peek.Action(id: "skip", title: L("Agora não", "Not now")),
            ],
            duration: nil
        )
        let reminder = Peek(symbol: "bell.fill", title: L("Resumo pronto", "Summary ready"))
        return [
            scene("notch-disguised", .disguised, height: 120),
            scene("notch-disguised-external", .disguised, isPhysical: false, height: 120),
            scene("notch-rested-on", .disguised, height: 120) { $0.swell(true) },
            scene("notch-pulled", .disguised, height: 160) { $0.pull(by: 34, isEnough: false) },
            scene("notch-pulled-enough", .disguised, height: 160) { $0.pull(by: 62, isEnough: true) },
            scene("notch-pulled-external", .disguised, isPhysical: false, height: 160) { $0.pull(by: 62, isEnough: true) },
            scene("notch-pulled-meeting", .compact(meeting), height: 160) { $0.pull(by: 62, isEnough: true) },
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
        _ name: String, _ phase: NotchPhase, isPhysical: Bool = true, height: CGFloat, hold: (NotchPresentation) -> Void = { _ in }
    ) -> SnapshotScene {
        let notch = isPhysical ? sampleNotch : CGSize(width: NotchGeometry.virtualWidth, height: 24)
        let presentation = NotchPresentation(phase: phase, notchSize: notch, hasPhysicalNotch: isPhysical)
        hold(presentation)
        return scene(name, presentation, height: height, slots: sampleSlots(notch: notch))
    }

    /// The camera housing of a 14-inch MacBook Pro.
    public static let sampleNotch = CGSize(width: 185, height: 32)

    /// The notch at rest in one phase, over a fake desktop.
    /// - Parameter model: of real screens, which ask it for the height of what they show.
    public static func scene(
        _ name: String, _ phase: NotchPhase, notch: CGSize = sampleNotch, isPhysical: Bool = true, height: CGFloat,
        model: NotchModel? = nil, slots: NotchSlots
    ) -> SnapshotScene {
        let presentation = NotchPresentation(phase: phase, notchSize: notch, hasPhysicalNotch: isPhysical)
        // The part of the window layer, which is not here.
        model?.onFit = { [weak model] in _ = presentation.fit(model?.panelHeight) }
        return scene(name, presentation, height: height, slots: slots)
    }

    private static func scene(
        _ name: String, _ presentation: NotchPresentation, height: CGFloat, slots: NotchSlots
    ) -> SnapshotScene {
        let size = CGSize(width: NotchLayout.canvas.width, height: height), notch = presentation.notchSize
        return SnapshotScene(name, size: size) {
            ZStack(alignment: .top) {
                SampleDesktop(menuBarHeight: notch.height, notch: presentation.hasPhysicalNotch ? notch : nil)
                NotchContainer(presentation: presentation, slots: slots)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipped()
        }
    }

    private static func sampleSlots(notch: CGSize) -> NotchSlots {
        NotchSlots(
            background: { _ in Color.black },
            expanded: { SamplePanel(route: $0, notch: notch).nocthlyEnvironment() },
            navigation: { SampleNavigation(current: $0.tab).nocthlyEnvironment() },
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

/// Enough of a screen to fill the panel. The real ones are in the scenes of the shell, which knows them.
private struct SamplePanel: View {
    let route: NotchRoute
    @State private var notch: NotchModel

    init(route: NotchRoute, notch size: CGSize) {
        self.route = route
        let model = NotchModel()
        model.notchSize = size
        _notch = State(initialValue: model)
    }

    var body: some View {
        if route.tab == nil {
            VStack(spacing: NTheme.Space.l) {
                NocthlyFace(mood: .neutral).frame(width: 44, height: 44)
                Text(L("Eu moro aqui em cima.", "I live up here.")).nText(.heading, NTheme.textPrimary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            NScreen(notch, title: route.tab?.sampleTitle) {
                NIconButton("ellipsis", label: L("Mais", "More")) {}
            } content: {
                VStack(spacing: 0) {
                    ForEach(0..<rows.count, id: \.self) { index in
                        let row = rows[index]
                        HStack(spacing: NTheme.Space.m) {
                            Image(systemName: row.symbol).font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textSecondary).frame(width: 18)
                            Text(row.name).nText(.body, NTheme.textPrimary)
                            Spacer()
                            Text(verbatim: row.time).nText(.caption, NTheme.textTertiary)
                        }
                        .frame(height: 30)
                    }
                }
                .padding(.horizontal, NTheme.Space.inset)
                .padding(.top, NTheme.Space.m)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private var rows: [(symbol: String, name: String, time: String)] {
        [
            ("waveform", L("Revisão de lançamento", "Launch review"), "10:00"),
            ("doc.text", L("Checklist de lançamento", "Launch checklist"), "9:42"),
            ("bubble", L("Pendências do lançamento", "What is left for the launch"), "9:15"),
        ]
    }
}

private struct SampleNavigation: View {
    let current: NotchRoute.Tab?

    var body: some View {
        HStack(spacing: NTheme.Space.xs + 2) {
            NPill(
                NotchRoute.Tab.allCases.map { NOption($0, $0.sampleTitle, symbol: $0.sampleSymbol) }, selection: current,
                label: L("Telas do Nocthly", "Nocthly screens")
            ) { _ in }
            NIconButton("chevron.up", label: L("Fechar", "Close"), kind: .ghost, side: 36) {}
                .background(NTheme.panel, in: Circle())
                .overlay { Circle().strokeBorder(NTheme.line, lineWidth: NTheme.hairline) }
        }
        .padding(.leading, 36 + NTheme.Space.xs + 2)
    }
}

/// The same words and symbols as the navigation of the shell.
private extension NotchRoute.Tab {
    var sampleTitle: String {
        switch self {
        case .home: L("Início", "Home")
        case .assistant: L("Assistente", "Assistant")
        case .meetings: L("Reuniões", "Meetings")
        case .notes: L("Notas", "Notes")
        case .captures: L("Capturas", "Captures")
        case .clipboard: L("Copiados", "Clipboard")
        case .connections: L("Conexões", "Connections")
        case .settings: L("Ajustes", "Settings")
        }
    }

    var sampleSymbol: String {
        switch self {
        case .home: "house"
        case .assistant: "bubble"
        case .meetings: "waveform"
        case .notes: "doc.text"
        case .captures: "viewfinder"
        case .clipboard: "doc.on.clipboard"
        case .connections: "square.grid.2x2"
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
