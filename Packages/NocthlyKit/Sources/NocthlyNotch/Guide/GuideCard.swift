import Accessibility
import NocthlyCore
import NocthlyDesign
import Observation
import SwiftUI

/// What the card says now.
@Observable
final class GuideCardModel {
    var kind = PermissionKind.screenRecording
    var side = GuideGeometry.Side.right
    var hint = GuideHint.none
    var isGranted = false
    /// Only an administrator can turn it on.
    var needsAdministrator = false
    /// Out of the notch and in place.
    var isOut = false
    /// Where this copy of the app is, when the person would not find it by themselves.
    var path: String?
    /// Freezes the switch, for a scene.
    @ObservationIgnored var preview: Bool?
}

/// Stands beside System Settings: the row to look for, with its switch turning on.
struct GuideCard: View {
    let model: GuideCardModel
    let onCopy: @MainActor (String) -> Void
    let onLater: @MainActor () -> Void
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    /// Of the drawing, the longest hint included. The window is larger by `margin`, for the shadow.
    static let size = CGSize(width: 272, height: 176)
    static let margin: CGFloat = 32

    var body: some View {
        card
            .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
            .padding(Self.margin)
            .scaleEffect(model.isOut || reduceMotion ? 1 : 0.24)
            .opacity(model.isOut ? 1 : 0)
            .nAnimation(.route, value: model.isOut)
            .nAnimation(.control, value: model.isGranted)
            .nAnimation(.control, value: model.hint)
            .onChange(of: model.isOut) { _, isOut in if isOut { announce(title) } }
            .onChange(of: model.isGranted) { _, isGranted in if isGranted { announce(title) } }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(spacing: NTheme.Space.s) {
                if !model.isGranted { Pointer(side: model.side) }
                Text(title).nText(.title, NTheme.textPrimary).contentTransition(.opacity)
                Spacer(minLength: 0)
                if !model.isGranted { NIconButton("xmark", label: L("Agora não", "Not now"), action: onLater) }
            }
            .frame(height: NTheme.minimumTarget)
            AppRow(isGranted: model.isGranted, preview: model.preview)
            if let note, !model.isGranted {
                VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                    Text(note).nText(.caption, NTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    if model.hint == .add, let path = model.path { CopyButton { onCopy(path) } }
                }
                .transition(.opacity)
            }
        }
        .padding(.leading, NTheme.Space.l)
        .padding(.trailing, NTheme.Space.m)
        .padding(.top, NTheme.Space.s)
        .padding(.bottom, NTheme.Space.l)
        .frame(width: Self.size.width, alignment: .leading)
        .background(NTheme.panel, in: shape)
        .overlay { shape.strokeBorder(NTheme.line, lineWidth: NTheme.hairline) }
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
        .accessibilityElement(children: .contain)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.panel - 6, style: .continuous) }

    private var title: String { model.isGranted ? L("Pronto", "All set") : L("Ligue o Nocthly", "Turn on Nocthly") }

    /// One thing at a time, the most useful one.
    private var note: String? {
        switch model.hint {
        case .add where model.kind.isSwitchedInSettings:
            return L("Não está na lista? Clique em + e escolha o Nocthly.", "Not in the list? Click + and choose Nocthly.")
        case .renew where model.kind.isSwitchedInSettings:
            return L("Já está ligado? Tire o Nocthly com − e ligue de novo.", "Already on? Remove Nocthly with − and turn it on again.")
        default: break
        }
        if model.kind == .systemAudio { return L("Na segunda lista, mais abaixo.", "In the second list, further down.") }
        return model.needsAdministrator ? L("O macOS vai pedir a senha de um administrador.", "macOS will ask for an administrator's password.") : nil
    }

    private func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }
}

/// The app's row the way System Settings draws it.
private struct AppRow: View {
    let isGranted: Bool
    let preview: Bool?

    var body: some View {
        HStack(spacing: NTheme.Space.s + 2) {
            FaceView()
                .foregroundStyle(NTheme.textPrimary)
                .frame(width: 13, height: 12)
                .frame(width: 22, height: 22)
                .background(NTheme.panel, in: RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
            Text(verbatim: "Nocthly").nText(.label, NTheme.textPrimary)
            Spacer(minLength: 0)
            ZStack(alignment: .trailing) {
                if isGranted {
                    NCheckmark(size: 16).transition(.scale(scale: 0.5).combined(with: .opacity))
                } else {
                    TurningSwitch(preview: preview).transition(.opacity)
                }
            }
        }
        .padding(.horizontal, NTheme.Space.m)
        .frame(height: NTheme.Space.row + 4)
        .background(NTheme.surfaceActive, in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Turns on three times under a pointer and rests: whoever has not understood by then needs words, not more motion.
private struct TurningSwitch: View {
    let preview: Bool?
    @State private var isOn = false
    @State private var isNear = false
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        let isOn = preview ?? isOn
        Capsule()
            .fill(isOn ? Color.accentColor : NTheme.surfacePressed)
            .frame(width: 30, height: 18)
            .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(NTheme.textPrimary).frame(width: 14, height: 14).padding(2) }
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "cursorarrow")
                    .font(NTheme.Fonts.symbol(14, weight: .medium))
                    .foregroundStyle(NTheme.textPrimary)
                    .shadow(color: .black, radius: 1)
                    .offset(x: isNear || preview != nil ? 4 : 14, y: isNear || preview != nil ? 11 : 24)
                    .opacity(isNear || preview != nil ? 1 : 0)
            }
            .task { await play() }
    }

    private func play() async {
        guard preview == nil else { return }
        guard !reduceMotion else {
            isOn = true
            return
        }
        let glide = NMotion.route.animation(), flip = NMotion.control.animation()
        do {
            try await Task.sleep(for: .milliseconds(450))
            for round in 1...3 {
                withAnimation(glide) { isNear = true }
                try await Task.sleep(for: .milliseconds(520))
                withAnimation(flip) { isOn = true }
                try await Task.sleep(for: .milliseconds(1100))
                withAnimation(glide) { isNear = false }
                guard round < 3 else { return }
                try await Task.sleep(for: .milliseconds(400))
                withAnimation(flip) { isOn = false }
                try await Task.sleep(for: .milliseconds(380))
            }
        } catch {
            // The card left. The next one starts over.
        }
    }
}

/// Leans towards the list a few times.
private struct Pointer: View {
    let side: GuideGeometry.Side
    @State private var leans = 0
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        let isAcross = side != .below, sign: CGFloat = side == .right || side == .below ? -1 : 1
        let distance: CGFloat = leans.isMultiple(of: 2) ? 0 : 4 * sign
        Image(systemName: symbol)
            .font(NTheme.Fonts.symbol(13, weight: .medium))
            .foregroundStyle(NTheme.textSecondary)
            .contentTransition(.symbolEffect(.replace))
            .offset(x: isAcross ? distance : 0, y: isAcross ? 0 : distance)
            .task {
                guard !reduceMotion else { return }
                for _ in 0..<6 {
                    do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
                    withAnimation(.easeInOut(duration: 0.4)) { leans += 1 }
                }
            }
            .accessibilityHidden(true)
    }

    private var symbol: String {
        switch side {
        case .right: "arrow.left"
        case .left, .over: "arrow.right"
        case .below: "arrow.up"
        }
    }
}

private struct CopyButton: View {
    let onCopy: @MainActor () -> Void
    @State private var isCopied = false

    var body: some View {
        NButton(
            isCopied ? L("Copiado", "Copied") : L("Copiar o caminho do app", "Copy the app's path"),
            symbol: isCopied ? "checkmark" : "doc.on.doc", kind: .ghost, size: .small
        ) {
            onCopy()
            isCopied = true
        }
        .padding(.leading, -NTheme.Space.s)
    }
}
