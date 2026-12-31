import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What is playing on the Mac, in whatever app: the cover, its light over the panel, and the controls the app accepts.
public struct PlayerRootView: View {
    @State private var model: PlayerModel
    @FocusState private var isFocused: Bool

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.init(model: PlayerModel(services: services, notch: notch, settings: settings))
    }

    init(model: PlayerModel) { _model = State(initialValue: model) }

    public var body: some View {
        let layout = PlayerLayout(notchHeight: model.notch.notchSize.height)
        NScreen(model.notch, back: NBack(L("Início", "Home")) { [model] in model.goBack() }) {
            if !model.isOff, let track = model.track { SourceButton(model: model, playing: track.playing) }
        } content: {
            ZStack {
                if model.isOff {
                    PlayerOff(model: model).transition(.opacity)
                } else if let track = model.track {
                    PlayerStage(model: model, track: track, layout: layout).transition(.opacity)
                } else if model.hasAnswer {
                    PlayerEmpty(model: model).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nAnimation(.page, value: model.isOff)
        }
        .background { if !model.isOff, let track = model.track { PlayerGlow(colors: track.art.colors, isLit: model.playing?.isPlaying == true) } }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.space, .leftArrow, .rightArrow], phases: [.down, .repeat]) { press in handle(press) }
        .task {
            isFocused = true
            await model.followMedia()
        }
        .task { await model.followSource() }
        .task(id: model.isIdle) { if model.isIdle { await model.findPlayers() } }
        .onDisappear { model.stop() }
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        guard let action = PlayerKey(press.key, isCommand: press.modifiers.contains(.command), isRepeat: press.phase == .repeat) else {
            return .ignored
        }
        model.perform(action)
        return .handled
    }
}

/// What a key does here.
nonisolated enum PlayerKey: Hashable, Sendable {
    case toggle, skip(TimeInterval), change(Int)

    static let seconds: TimeInterval = 15

    init?(_ key: KeyEquivalent, isCommand: Bool, isRepeat: Bool) {
        switch key {
        // Held down, it would play and pause many times.
        case .space where !isCommand && !isRepeat: self = .toggle
        case .leftArrow: self = isCommand ? .change(-1) : .skip(-Self.seconds)
        case .rightArrow: self = isCommand ? .change(1) : .skip(Self.seconds)
        default: return nil
        }
    }
}

extension PlayerModel {
    func perform(_ key: PlayerKey) {
        switch key {
        case .toggle: if isOver { resume() } else { toggle() }
        case .skip(let seconds): skip(seconds)
        case .change(let step): change(by: step)
        }
    }
}

/// Where it comes from: the icon of the app and its name. It leads there, and is only text until the pointer is over it.
private struct SourceButton: View {
    let model: PlayerModel
    let playing: NowPlaying

    var body: some View {
        TouchButton(in: Capsule()) { model.open(playing.appID) } surface: { touch in
            HStack(spacing: 7) {
                NAppIcon(playing.appID, name: playing.appName, size: 18)
                Text(playing.appName).nText(.body).lineLimit(1)
            }
            .id(playing.appID)
            .transition(.opacity)
            .foregroundStyle(touch.isHovered ? NTheme.textPrimary : NTheme.textSecondary)
            .padding(.leading, 6)
            .padding(.trailing, 8)
            .frame(height: NTheme.minimumTarget)
            .background(NTheme.textPrimary.opacity(touch.isPressed ? 0.14 : touch.isHovered ? 0.08 : 0), in: Capsule())
            .animation(NMotion.hover, value: touch)
        }
        .nAnimation(.control, value: playing.appID)
        .accessibilityLabel(L("Ir para \(playing.appName)", "Go to \(playing.appName)"))
    }
}
