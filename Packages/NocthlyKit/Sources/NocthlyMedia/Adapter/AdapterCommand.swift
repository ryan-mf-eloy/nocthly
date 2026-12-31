import Foundation
import NocthlyCore

/// The commands of MediaRemote that the adapter passes on.
enum AdapterCommand {
    private enum Number {
        static let play = 0, pause = 1, toggle = 2, next = 4, previous = 5, seek = 24, repeats = 25, shuffle = 26
    }

    /// What the buttons of the player can do, out of what the app takes.
    static func kinds(accepted: Set<Int>?, isPlaying: Bool, hasEnd: Bool) -> Set<MediaCommand.Kind> {
        guard let accepted else { return hasEnd ? [.toggle, .play, .pause, .next, .previous, .seek, .skip] : [.toggle, .play, .pause] }
        var kinds: Set<MediaCommand.Kind> = []
        let toggles = accepted.contains(Number.toggle)
        if toggles || accepted.contains(Number.play) { kinds.insert(.play) }
        if toggles || accepted.contains(Number.pause) { kinds.insert(.pause) }
        if kinds.contains(isPlaying ? .pause : .play) { kinds.insert(.toggle) }
        if accepted.contains(Number.next) { kinds.insert(.next) }
        if accepted.contains(Number.previous) { kinds.insert(.previous) }
        // The commands for 15 seconds do nothing in Music and IINA, so a skip is a seek and needs the same things.
        if accepted.contains(Number.seek), hasEnd { kinds.formUnion([.seek, .skip]) }
        if accepted.contains(Number.shuffle) { kinds.insert(.shuffle) }
        if accepted.contains(Number.repeats) { kinds.insert(.repeats) }
        return kinds
    }

    /// What to ask the script for. `nil` for what the caller has to turn into something else first.
    static func arguments(for command: MediaCommand, accepted: Set<Int>?) -> [String]? {
        /// The exact one, since the person saw a state and wants the other. Only an app that says it takes nothing but the
        /// toggle gets that: when the state changed on the way, it would do the opposite.
        func send(_ number: Int) -> [String] {
            ["send", String(accepted.map { $0.contains(number) } ?? true ? number : Number.toggle)]
        }
        switch command {
        case .play: return send(Number.play)
        case .pause: return send(Number.pause)
        case .next: return ["send", String(Number.next)]
        case .previous: return ["send", String(Number.previous)]
        case .seek(let position): return ["seek", String(Int(max(position, 0) * 1_000_000))]
        case .setShuffle(let isOn): return ["shuffle", isOn ? "3" : "1"]
        case .setRepeat(.off): return ["repeat", "1"]
        case .setRepeat(.one): return ["repeat", "2"]
        case .setRepeat(.all): return ["repeat", "3"]
        case .toggle, .skip: return nil
        }
    }
}
