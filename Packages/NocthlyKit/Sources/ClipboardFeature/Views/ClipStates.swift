import Accessibility
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Before the first click: what it keeps, what it never keeps and where. macOS may ask something right after the click,
/// so it is the click that starts everything.
struct ClipFirstUse: View {
    let isStarting: Bool
    /// The one thing that goes out is said before it is turned on.
    let visitsSites: Bool
    let onStart: @MainActor () -> Void

    var body: some View {
        VStack(spacing: NTheme.Space.xxl) {
            HStack(alignment: .top, spacing: NTheme.Space.xxl) {
                ForEach(Array(promises.enumerated()), id: \.offset) { index, promise in
                    VStack(spacing: NTheme.Space.m) {
                        Image(systemName: promise.symbol).font(NTheme.Fonts.symbol(30, weight: .ultraLight)).foregroundStyle(NTheme.textPrimary)
                            .frame(height: 36).accessibilityHidden(true)
                        VStack(spacing: 3) {
                            Text(promise.title).nText(.label, NTheme.textPrimary)
                            Text(promise.detail).nText(.caption, NTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: 176)
                    .accessibilityElement(children: .combine)
                    .staggeredAppear(index: index)
                }
            }
            NButton(L("Guardar o que eu copio", "Keep what I copy"), kind: .primary, isLoading: isStarting, action: onStart)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, NTheme.Space.m)
    }

    private var promises: [(symbol: String, title: String, detail: String)] {
        [
            ("square.on.square", L("Tudo volta com um clique", "All of it, a click away"), L("Textos, links, imagens, arquivos e cores", "Text, links, images, files and colors")),
            ("lock.shield", L("Senhas ficam de fora", "Passwords stay out"), L("E chaves, cartões e o que o app marca como secreto", "And keys, cards and what apps mark as secret")),
            (
                "laptopcomputer", L("Só neste Mac", "Only on this Mac"),
                visitsSites
                    ? L("Para a prévia de um link, o site dele vê uma visita", "For the preview of a link, its site sees a visit")
                    : L("A IA só vê o que você escolher mostrar", "The AI only sees what you choose to show")
            ),
        ]
    }
}

/// One line on the panel about how things are, with what can be done about it.
struct ClipLine: View {
    let symbol: String
    let text: String
    var detail: String?
    var actionTitle: String?
    var action: @MainActor () -> Void = {}

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            Image(systemName: symbol).font(NTheme.Fonts.symbol(12.5)).foregroundStyle(NTheme.textSecondary).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                Text(text).nText(.body, NTheme.textPrimary).lineLimit(1).layoutPriority(1)
                if let detail { Text(detail).nText(.caption, NTheme.textSecondary).lineLimit(1) }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: NTheme.Space.s)
            if let actionTitle { NButton(actionTitle, size: .small, action: action) }
        }
        .frame(height: ClipLine.height)
    }

    static let height: CGFloat = 32
}

/// What was just left out, and why. It goes away by itself, and waits for whoever is reading.
struct RefusalLine: View {
    let refusal: ClipRefusal
    let onSettings: @MainActor () -> Void
    let onDone: @MainActor () -> Void
    @State private var isHovered = false

    private struct Countdown: Hashable {
        var refusal: ClipRefusal
        var isHovered: Bool
    }

    var body: some View {
        let words = ClipWords.refusal(refusal), canAllow = ClipWords.canBeAllowed(refusal.reason)
        ClipLine(
            symbol: refusal.reason == .notWritten ? "exclamationmark.triangle" : "lock.shield", text: words.what, detail: words.why,
            actionTitle: canAllow ? L("Ajustar", "Adjust") : nil, action: onSettings
        )
        .onHover { isHovered = $0 }
        .task(id: Countdown(refusal: refusal, isHovered: isHovered)) {
            guard !isHovered, (try? await Task.sleep(for: .seconds(8))) != nil else { return }
            onDone()
        }
        .task(id: refusal) { AccessibilityNotification.Announcement("\(words.what). \(words.why)").post() }
    }
}

/// Says that something is on its way, but only when it takes long enough to wonder.
struct LateSpinner: View {
    let label: String
    @State private var isShown = false

    var body: some View {
        NSpinner(size: 18)
            .opacity(isShown ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(label)
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                withAnimation(NMotion.fade) { isShown = true }
            }
    }
}
