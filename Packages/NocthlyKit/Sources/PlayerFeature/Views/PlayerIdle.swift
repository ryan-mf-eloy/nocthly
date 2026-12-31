import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Beside the last thing that played: again, or something else.
struct OverControls: View {
    let model: PlayerModel

    var body: some View {
        if model.isBlocked {
            PlayerObstacle(model: model)
        } else {
            HStack(spacing: NTheme.Space.xs) {
                NButton(L("Tocar de novo", "Play again"), symbol: "play.fill", kind: .primary, isLoading: model.isResuming) { model.resume() }
                Spacer(minLength: NTheme.Space.m)
                ForEach(model.players) { app in PlayerAppButton(app: app, side: 26) { model.open(app.id) } }
            }
        }
    }
}

/// Nothing has played since the app started: the players of this Mac, to open one.
struct PlayerEmpty: View {
    let model: PlayerModel

    var body: some View {
        VStack(spacing: NTheme.Space.xl) {
            Text(L("Nada tocando", "Nothing playing")).nText(.heading, NTheme.textPrimary)
            if model.isBlocked {
                PlayerObstacle(model: model, isCentered: true)
            } else {
                HStack(alignment: .top, spacing: NTheme.Space.l) {
                    ForEach(model.players) { app in
                        PlayerAppButton(app: app, side: 44, showsName: true) { model.open(app.id) }
                    }
                }
                if model.source == .someApps, let limit = model.source?.problem { Text(limit).nText(.caption, NTheme.textSecondary) }
            }
        }
        .padding(.bottom, NTheme.Space.xl)
        .nAnimation(.control, value: model.players)
        .nAnimation(.control, value: model.source)
    }
}

/// What keeps the player from working, in one line, with the way to solve it.
struct PlayerObstacle: View {
    let model: PlayerModel
    var isCentered = false

    var body: some View {
        VStack(alignment: isCentered ? .center : .leading, spacing: NTheme.Space.m) {
            Text(model.source?.problem ?? "").nText(.body, NTheme.textSecondary).lineLimit(2)
            if model.isDenied {
                NButton(L("Abrir Ajustes do Sistema", "Open System Settings"), kind: .primary) { model.openPermission() }
            } else {
                NButton(L("Procurar atualização", "Look for an update"), kind: .primary) { model.openUpdates() }
            }
        }
    }
}

struct PlayerOff: View {
    let model: PlayerModel

    var body: some View {
        NEmptyState(
            L("O player está desligado", "The player is off"), symbol: "music.note", actionTitle: L("Ligar", "Turn on")
        ) { model.turnOn() }
        .padding(.bottom, NTheme.Space.m)
    }
}

/// The icon of a player. It opens.
private struct PlayerAppButton: View {
    let app: MediaPlayerApp
    let side: CGFloat
    var showsName = false
    let action: @MainActor () -> Void
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        let button = TouchButton(in: RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous), action: action) { touch in
            VStack(spacing: NTheme.Space.s) {
                NAppIcon(app.id, name: app.name, size: side)
                    .scaleEffect(reduceMotion ? 1 : touch.isPressed ? 0.92 : touch.isHovered ? 1.08 : 1)
                    .opacity(touch.isPressed && reduceMotion ? 0.7 : 1)
                    .animation(.spring(response: 0.28, dampingFraction: 0.6), value: touch)
                if showsName {
                    Text(app.name).nText(.caption, touch.isHovered ? NTheme.textPrimary : NTheme.textSecondary).lineLimit(1)
                }
            }
            .frame(minWidth: showsName ? 72 : side + 6, minHeight: side + 6)
        }
        .accessibilityLabel(L("Abrir \(app.name)", "Open \(app.name)"))
        if showsName { button } else { button.nTooltip(app.name) }
    }
}
