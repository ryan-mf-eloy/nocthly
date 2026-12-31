import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What opens up with a permission. Each one is asked for with one click, or later, where it is needed.
struct AbilitiesStep: View {
    let model: OnboardingModel
    @Environment(\.onboardingToday) private var today

    var body: some View {
        VStack(spacing: 0) {
            StepTitle(L("O que mais posso fazer?", "What else can I do?")).padding(.top, OnboardingLayout.title)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Ability.allCases) { column($0) }
            }
            // Leaves room between the notes of the last line and the button.
            .padding(.top, NTheme.Space.l)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { await model.permissions.watch(Ability.allCases.flatMap(\.kinds)) }
    }

    private func column(_ ability: Ability) -> some View {
        let center = model.permissions, phase = center.phase(of: ability.kinds)
        return VStack(spacing: 0) {
            AbilityPicture(ability: ability, isOn: phase.isGranted, today: today ?? .now)
                .frame(height: 40)
                .accessibilityHidden(true)
            Text(ability.name).nText(.label, NTheme.textPrimary).padding(.top, 10)
            NPermissionButton(
                phase: phase, subject: ability.name, onAllow: { model.allow(ability) }, onReopen: { model.shared.services.system.reopen() }
            )
            .padding(.top, 10)
            note(ability, phase).padding(.top, 2)
        }
        .frame(width: 172)
        .nAnimation(.control, value: phase)
    }

    /// Only when there is something to know: which half is missing, or why it is not ready yet.
    @ViewBuilder
    private func note(_ ability: Ability, _ phase: PermissionPhase) -> some View {
        let steps = ability.kinds.map { NPermissionStep($0.whose, phase: model.permissions.phase(of: $0)) }
        if steps.count > 1, !phase.isGranted, steps.contains(where: { $0.phase != .idle }) {
            NPermissionSteps(steps).transition(.opacity)
        } else if case .blocked(let block) = phase {
            Text(block == .denied ? L("Bloqueado", "Blocked") : L("Falta reabrir o Nocthly", "Reopen Nocthly to finish"))
                .nText(.caption, NTheme.textSecondary)
                .transition(.opacity)
        } else if ability == .see, phase.isGranted {
            // Or the question that comes back after some weeks looks like something went wrong.
            Text(L("O macOS pergunta de novo às vezes", "macOS asks again now and then"))
                .nText(.caption, NTheme.textSecondary)
                .fixedSize()
                .transition(.opacity)
        }
    }
}

private struct AbilityPicture: View {
    let ability: Ability
    let isOn: Bool
    let today: Date

    var body: some View {
        switch ability {
        case .hear: VoicePicture(isOn: isOn)
        case .see: ScreenPicture(isOn: isOn)
        case .day: DayPicture(date: today)
        }
    }
}

/// A voice at rest. It speaks once when it can be heard.
private struct VoicePicture: View {
    let isOn: Bool
    @State private var levels = Self.rest
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    private static let rest: [Float] = [0.18, 0.45, 0.9, 0.6, 1, 0.5, 0.75, 0.38, 0.16]
    private static let words: [[Float]] = [
        [0.3, 0.7, 0.5, 1, 0.6, 0.9, 0.4, 0.6, 0.3], [0.5, 0.3, 0.8, 0.4, 0.9, 0.6, 1, 0.3, 0.4], [0.2, 0.6, 1, 0.7, 0.5, 1, 0.5, 0.7, 0.2],
    ]

    var body: some View {
        Waveform(levels: levels, color: NTheme.accentText.opacity(isOn ? 1 : 0.7), barWidth: 3, spacing: 4)
            .frame(height: 36)
            .task(id: isOn) {
                guard isOn, !reduceMotion else { return }
                for word in Self.words + [Self.rest] {
                    do { try await Task.sleep(for: .milliseconds(110)) } catch { return }
                    levels = word
                }
            }
    }
}

/// A window inside the corners of a camera, which close in on it once it can be seen.
private struct ScreenPicture: View {
    let isOn: Bool

    var body: some View {
        ZStack {
            Corners()
                .stroke(NTheme.textPrimary, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                .frame(width: isOn ? 44 : 48, height: isOn ? 34 : 38)
            VStack(alignment: .leading, spacing: 3) {
                Capsule().frame(width: 12, height: 2)
                Capsule().frame(width: 18, height: 2)
                Capsule().frame(width: 15, height: 2)
            }
            .foregroundStyle(NTheme.textPrimary.opacity(isOn ? 0.9 : 0.35))
        }
        .frame(width: 48, height: 38)
        .nAnimation(.compact, value: isOn)
    }
}

private nonisolated struct Corners: Shape {
    func path(in rect: CGRect) -> Path {
        let reach = min(rect.width, rect.height) * 0.26, radius = min(rect.width, rect.height) * 0.16
        var path = Path()
        for (x, y, dx, dy) in [
            (rect.minX, rect.minY, 1.0, 1.0), (rect.maxX, rect.minY, -1.0, 1.0),
            (rect.maxX, rect.maxY, -1.0, -1.0), (rect.minX, rect.maxY, 1.0, -1.0),
        ] {
            path.move(to: CGPoint(x: x, y: y + dy * reach))
            path.addLine(to: CGPoint(x: x, y: y + dy * radius))
            path.addQuadCurve(to: CGPoint(x: x + dx * radius, y: y), control: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + dx * reach, y: y))
        }
        return path
    }
}

/// The page of today.
private struct DayPicture: View {
    let date: Date

    var body: some View {
        let locale = AppLanguage.current.locale
        VStack(spacing: -1) {
            Text(date.formatted(.dateTime.weekday(.abbreviated).locale(locale)).replacingOccurrences(of: ".", with: ""))
                .nText(.captionStrong, NTheme.danger)
            Text(date.formatted(.dateTime.day().locale(locale))).nText(.heading, NTheme.textPrimary)
        }
        .frame(width: 42, height: 40)
        .overlay {
            RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous).strokeBorder(NTheme.textPrimary.opacity(0.32), lineWidth: 1.5)
        }
    }
}

private nonisolated struct TodayKey: EnvironmentKey {
    static let defaultValue: Date? = nil
}

nonisolated extension EnvironmentValues {
    /// The day on the calendar, for snapshots that stay the same.
    var onboardingToday: Date? {
        get { self[TodayKey.self] }
        set { self[TodayKey.self] = newValue }
    }
}
