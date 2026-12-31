import Accessibility
import NocthlyCore
import SwiftUI

/// One of several permissions that a feature asks for in turn.
public nonisolated struct NPermissionStep: Hashable, Identifiable, Sendable {
    /// Whose it is, e.g. "Você" and "Os outros".
    public var name: String
    public var phase: PermissionPhase
    public var id: String { name }

    public init(_ name: String, phase: PermissionPhase) {
        self.name = name
        self.phase = phase
    }
}

/// Asks for a permission in the place that needs it: what it gives, and one button that turns into a tick.
///
///     NPermissionPrompt([.screenRecording], text: L("Ver a tela da reunião", "See the meeting's screen"), in: services)
///
/// It lies on the panel, with no box of its own.
public struct NPermissionPrompt: View {
    private let symbol: String
    private let text: String
    private let phase: PermissionPhase
    private let steps: [NPermissionStep]
    private let onAllow: @MainActor () -> Void
    private let onReopen: @MainActor () -> Void

    /// - Parameters:
    ///   - text: what the person gets, in one line. Not the name of the permission.
    ///   - steps: drawn as dots, for more than one permission in a row.
    ///   - onAllow: asks, also when macOS only lets System Settings change it.
    ///   - onReopen: quits and opens the app again, for a permission that is on and not usable yet.
    public init(
        symbol: String, text: String, phase: PermissionPhase, steps: [NPermissionStep] = [],
        onAllow: @escaping @MainActor () -> Void, onReopen: @escaping @MainActor () -> Void = {}
    ) {
        self.symbol = symbol
        self.text = text
        self.phase = phase
        self.steps = steps
        self.onAllow = onAllow
        self.onReopen = onReopen
    }

    /// Follows and drives the permissions of the app. Two or more are asked one after the other.
    public init(_ kinds: [PermissionKind], text: String, in services: AppServices) {
        let center = services.permissionCenter
        self.init(
            symbol: kinds.first?.symbol ?? "lock", text: text, phase: center.phase(of: kinds),
            steps: kinds.count > 1 ? kinds.map { NPermissionStep($0.whose, phase: center.phase(of: $0)) } : [],
            onAllow: { Task { await center.ask(kinds) } }, onReopen: { services.system.reopen() }
        )
    }

    private var isBlocked: Bool { phase == .blocked(.denied) }

    public var body: some View {
        HStack(spacing: NTheme.Space.m) {
            Image(systemName: symbol)
                .font(NTheme.Fonts.symbol(16))
                .foregroundStyle(isBlocked ? NTheme.textTertiary : NTheme.textSecondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(text).nText(.label, NTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                if steps.isEmpty { note } else { NPermissionSteps(steps) }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: NTheme.Space.s)
            NPermissionButton(phase: phase, subject: text, onAllow: onAllow, onReopen: onReopen)
        }
        .frame(minHeight: NTheme.Space.row)
        .nAnimation(.control, value: phase)
        .nAnimation(.control, value: steps)
    }

    @ViewBuilder
    private var note: some View {
        if let words = phase.words, phase != .granted {
            Text(words).nText(.caption, NTheme.textSecondary).contentTransition(.opacity).transition(.opacity)
        }
    }
}

/// The button of a permission. It waits with the person and becomes a tick.
public struct NPermissionButton: View {
    private let phase: PermissionPhase
    private let subject: String
    private let title: String?
    private let size: NButton.Size
    private let onAllow: @MainActor () -> Void
    private let onReopen: @MainActor () -> Void

    /// - Parameters:
    ///   - subject: what it is for, for VoiceOver.
    ///   - title: instead of "Permitir".
    public init(
        phase: PermissionPhase, subject: String, title: String? = nil, size: NButton.Size = .small,
        onAllow: @escaping @MainActor () -> Void, onReopen: @escaping @MainActor () -> Void = {}
    ) {
        self.phase = phase
        self.subject = subject
        self.title = title
        self.size = size
        self.onAllow = onAllow
        self.onReopen = onReopen
    }

    public var body: some View {
        ZStack(alignment: .trailing) {
            switch phase {
            case .granted: tick.transition(.scale(scale: 0.7).combined(with: .opacity))
            case .blocked(.needsReopening): button(L("Reabrir", "Reopen"), onReopen)
            case .blocked(.denied), .waiting: button(L("Abrir Ajustes", "Open Settings"), onAllow)
            case .idle, .asking: button(title ?? L("Permitir", "Allow"), onAllow)
            }
        }
        .nAnimation(.control, value: phase)
        .onChange(of: phase) { _, new in
            if let words = new.words { AccessibilityNotification.Announcement("\(subject). \(words)").post() }
        }
    }

    private func button(_ title: String, _ action: @escaping @MainActor () -> Void) -> some View {
        NButton(title, size: size, isLoading: phase == .asking, action: action)
            .accessibilityLabel("\(title): \(subject)")
            .accessibilityHint(phase.isBusy ? phase.words ?? "" : "")
            .transition(.opacity)
    }

    private var tick: some View {
        HStack(spacing: 6) {
            NCheckmark(size: 13).accessibilityHidden(true)
            Text(L("Pronto", "Done")).nText(size == .large ? .title : .label, NTheme.textPrimary)
        }
        .frame(minHeight: size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(subject): \(L("Permitido", "Allowed"))")
    }
}

/// Dots with names that fill as each permission is given.
public struct NPermissionSteps: View {
    private let steps: [NPermissionStep]

    public init(_ steps: [NPermissionStep]) { self.steps = steps }

    public var body: some View {
        HStack(spacing: NTheme.Space.m) {
            ForEach(steps) { step in
                HStack(spacing: 5) {
                    PermissionDot(phase: step.phase)
                    Text(step.name).nText(.caption, step.phase.isGranted || step.phase.isBusy ? NTheme.textPrimary : NTheme.textSecondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(step.name)
                .accessibilityValue(step.phase.words ?? L("Falta permitir", "Not allowed yet"))
            }
        }
        .nAnimation(.control, value: steps)
    }
}

/// Empty, breathing while macOS asks, then full.
private struct PermissionDot: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isBreathing = false
    let phase: PermissionPhase

    var body: some View {
        Circle()
            .strokeBorder(color, lineWidth: 1)
            .background { Circle().fill(color.opacity(phase.isGranted || phase.isBusy ? 1 : 0)) }
            .frame(width: 7, height: 7)
            .scaleEffect(phase.isBusy && isBreathing && !reduceMotion ? 0.6 : 1)
            .animation(
                phase.isBusy && !reduceMotion ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true) : NMotion.fade,
                value: isBreathing
            )
            .onChange(of: phase.isBusy, initial: true) { _, isBusy in isBreathing = isBusy }
    }

    private var color: Color {
        switch phase {
        case .granted: NTheme.success
        case .blocked: NTheme.warning
        case .asking, .waiting: NTheme.textPrimary
        case .idle: NTheme.textTertiary
        }
    }
}

nonisolated extension PermissionKind {
    /// Whom it lets the app hear. The other kinds are always asked alone.
    public var whose: String {
        switch self {
        case .microphone: L("Você", "You")
        case .systemAudio: L("Os outros", "The others")
        case .screenRecording, .calendar, .reminders: name
        }
    }
}
