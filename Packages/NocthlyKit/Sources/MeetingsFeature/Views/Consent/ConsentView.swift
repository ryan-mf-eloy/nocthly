import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The step before listening: what is heard, where it goes, the notice for the others, and one button that says they
/// were told.
struct ConsentView: View {
    let model: MeetingsModel
    @Bindable var consent: ConsentModel
    @State private var contentHeight: CGFloat = 0

    private static let button: CGFloat = 34

    /// What has to be ready for the first words.
    private struct Listening: Hashable {
        var engine: TranscriptionEngineID
        var language: String?
    }

    var body: some View {
        NScreen(model.notch, back: NBack(L("Reuniões", "Meetings")) { model.cancelConsent() }) {
            VStack(alignment: .leading, spacing: 0) {
                NScroll {
                    VStack(alignment: .leading, spacing: NTheme.Space.l) {
                        title
                        if let problem = consent.problem {
                            NBanner(problem, kind: .danger, onClose: { consent.dismissProblem() }).transition(.opacity)
                        }
                        Voices(consent: consent)
                        Paths(consent: consent)
                        NoticeBubble(consent: consent)
                    }
                    .padding(.horizontal, NTheme.Space.inset)
                    .padding(.top, NTheme.Space.s)
                    .padding(.bottom, NTheme.Space.l)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                // The words of the button are the confirmation, so nothing else presses it: no Return, no default.
                NButton(L("Avisei a todos, começar", "I told everyone, start"), kind: .primary, size: .large, isLoading: consent.isStarting) {
                    Task { await model.confirmConsent() }
                }
                .frame(height: Self.button)
                .padding(.horizontal, NTheme.Space.inset)
                .padding(.bottom, NTheme.Space.l)
            }
        }
        .nAnimation(.control, value: consent.problem)
        .fitsPanel(model.notch, height: fittingHeight)
        .task { await consent.followPermissions() }
        .task {
            // The event tells the project. Both can wait for a slow calendar, and nothing else does.
            await consent.findEvent()
            await consent.findPlace()
        }
        .task(id: Listening(engine: consent.disclosure.engine, language: consent.language)) { await consent.warmUp() }
        .onChange(of: model.settings.settings) { consent.follow($1) }
    }

    /// Nothing of this may be below the edge, so the panel stretches when a message or a long name needs it.
    private var fittingHeight: CGFloat? {
        let height = contentHeight + model.notch.headerHeight + Self.button + NTheme.Space.l
        return height > NotchLayout.size(for: .meetings(meeting: nil)).height ? height : nil
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            HStack(spacing: NTheme.Space.m) {
                if consent.service != nil || consent.app != nil {
                    CallMark(service: consent.service, app: consent.app, name: consent.disclosure.appName ?? consent.service ?? "", size: 22)
                }
                Text(consent.title).nText(.display, NTheme.textPrimary).lineLimit(1).minimumScaleFactor(0.8).contentTransition(.opacity)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            // All of it already chosen, so it asks nothing.
            HStack(spacing: NTheme.Space.xs) {
                LanguageChip(selected: consent.language, isMain: consent.disclosure.engine.sendsAudio) { model.speak($0) }
                if let link = consent.link {
                    NEventChip(
                        link.event.map(LinkedEvent.init), beside: consent.title, at: model.clock.now(), in: model.services, calendar: model.clock.calendar
                    ) { event in Task { await consent.link(to: event) } }
                        .transition(.opacity)
                }
                if let place = consent.place {
                    NProjectChip(model.projects, selected: place.project, maximum: 180) { consent.choose($0) }.transition(.opacity)
                }
            }
            // Their signs line up with the title.
            .padding(.leading, -6)
        }
        .nAnimation(.control, value: consent.place)
        .nAnimation(.control, value: consent.link)
    }
}

/// Whose voice is heard, and whether macOS allows it yet.
private struct Voices: View {
    let consent: ConsentModel

    var body: some View {
        HStack(spacing: NTheme.Space.xxl) {
            Voice(symbol: "mic.fill", name: L("Você", "You"), sound: L("seu microfone", "your microphone"), phase: consent.phase(of: .microphone)) {
                Task { await consent.allow(.microphone) }
            } onReopen: { consent.reopen() }
            Voice(symbol: "person.2.fill", name: L("Os outros", "The others"), sound: consent.disclosure.sound, phase: consent.phase(of: .systemAudio)) {
                Task { await consent.allow(.systemAudio) }
            } onReopen: { consent.reopen() }
        }
    }
}

private struct Voice: View {
    let symbol: String
    let name: String
    let sound: String
    let phase: PermissionPhase?
    let onAllow: @MainActor () -> Void
    let onReopen: @MainActor () -> Void

    var body: some View {
        HStack(spacing: NTheme.Space.m) {
            Image(systemName: symbol).font(NTheme.Fonts.symbol(13)).foregroundStyle(phase == .granted ? NTheme.textPrimary : NTheme.textSecondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(name).nText(.label, NTheme.textPrimary)
                    if phase == .granted { NStatusDot(label: L("Permitido", "Allowed")).transition(.scale.combined(with: .opacity)) }
                }
                Text(isBlocked ? L("sem permissão", "not allowed") : sound)
                    .nText(.caption, isBlocked ? NTheme.warning : NTheme.textSecondary).lineLimit(1).contentTransition(.opacity)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let phase, !phase.isGranted {
                NPermissionButton(phase: phase, subject: sound, onAllow: onAllow, onReopen: onReopen).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, minHeight: NTheme.Space.row)
        .nAnimation(.control, value: phase)
    }

    private var isBlocked: Bool { phase == .blocked(.denied) }
}

/// Where the audio, the text and the images go, from one icon to the other.
private struct Paths: View {
    @Bindable var consent: ConsentModel

    var body: some View {
        let disclosure = consent.disclosure
        VStack(alignment: .leading, spacing: 0) {
            Path(text: disclosure.audio) {
                PathSymbol("waveform")
            } to: {
                if let service = disclosure.engine.serviceName {
                    ServiceIcon(id: disclosure.engine.rawValue, name: service, size: 16).frame(width: 28)
                } else {
                    PathSymbol(disclosure.keepsAudio ? "internaldrive" : "laptopcomputer")
                }
            }
            NDivider()
            Path(text: disclosure.text) {
                PathSymbol("text.alignleft")
            } to: {
                destination(disclosure.destination)
            }
            NDivider()
            HStack(spacing: NTheme.Space.m) {
                Path(text: L("O que os outros mostrarem na tela vira imagem", "What the others show on screen is kept as images")) {
                    PathSymbol("rectangle.inset.filled.and.person.filled")
                } to: {
                    PathSymbol("photo.on.rectangle").opacity(consent.keepsImages ? 1 : 0.4)
                }
                .opacity(consent.keepsImages ? 1 : 0.55)
                NToggle(label: L("Guardar imagens do que os outros mostrarem", "Keep images of what the others show"), isOn: $consent.keepsImages)
            }
        }
        .nAnimation(.control, value: consent.keepsImages)
    }

    @ViewBuilder
    private func destination(_ destination: MeetingDisclosure.Destination) -> some View {
        switch destination {
        case .thisMac: PathSymbol("laptopcomputer")
        case .providers(let providers):
            if providers.isEmpty {
                PathSymbol("sparkles")
            } else {
                HStack(spacing: 3) { ForEach(providers.prefix(2)) { ServiceIcon(id: $0.id, name: $0.name, size: providers.count > 1 ? 13 : 16) } }
                    .frame(width: 28)
            }
        }
    }

    private struct PathSymbol: View {
        let name: String
        init(_ name: String) { self.name = name }
        var body: some View {
            Image(systemName: name).font(NTheme.Fonts.symbol(13)).foregroundStyle(NTheme.textPrimary).frame(width: 28)
        }
    }

    private struct Path<From: View, To: View>: View {
        let text: String
        @ViewBuilder let from: () -> From
        @ViewBuilder let to: () -> To

        var body: some View {
            HStack(spacing: NTheme.Space.m) {
                HStack(spacing: 2) {
                    from()
                    Image(systemName: "arrow.right").font(NTheme.Fonts.symbol(9, weight: .medium)).foregroundStyle(NTheme.textTertiary)
                    to()
                }
                .padding(.leading, -4)
                .accessibilityHidden(true)
                Text(text).nText(.body, NTheme.textPrimary.opacity(0.85)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, NTheme.Space.xs)
            .frame(minHeight: NTheme.Space.row)
        }
    }
}

/// What to paste in the chat of the call. The whole message is the button that copies it.
private struct NoticeBubble: View {
    @Bindable var consent: ConsentModel
    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            NSectionHeader(L("Cole no chat da reunião", "Paste it in the meeting chat")) {
                NButton(other == .portuguese ? "Português" : "English", kind: .ghost, size: .small) { consent.noticeLanguage = other }
                    .accessibilityLabel(L("Trocar o idioma do aviso", "Change the language of the notice"))
            }
            QuietButton(cornerRadius: NTheme.Radius.card) {
                consent.copyNotice()
                copies += 1
            } label: { isHovered in
                HStack(alignment: .top, spacing: NTheme.Space.m) {
                    Text(consent.notice).nText(.body, NTheme.textPrimary).lineSpacing(2.5).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ZStack {
                        if isCopied { NCheckmark(size: 13) } else { Image(systemName: "doc.on.doc").font(NTheme.Fonts.symbol(12)) }
                    }
                    .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                    .frame(width: 16, height: 16)
                }
                .padding(.horizontal, NTheme.Space.m + 2)
                .padding(.vertical, NTheme.Space.m - 2)
                .background(isHovered ? NTheme.surfaceActive : NTheme.surface, in: bubble)
            }
            .copyFeedback(turn: copies, isCopied: $isCopied)
            .accessibilityLabel(consent.notice)
            .accessibilityHint(L("Copia o aviso", "Copies the notice"))
        }
        .nAnimation(.control, value: consent.notice)
        .nAnimation(.control, value: isCopied)
    }

    private var other: AppLanguage { consent.noticeLanguage == .portuguese ? .english : .portuguese }

    /// The corner of a message the person sends.
    private var bubble: UnevenRoundedRectangle {
        let radius = NTheme.Radius.popover
        return UnevenRoundedRectangle(
            topLeadingRadius: radius, bottomLeadingRadius: radius, bottomTrailingRadius: NTheme.Space.xs, topTrailingRadius: radius, style: .continuous
        )
    }
}
