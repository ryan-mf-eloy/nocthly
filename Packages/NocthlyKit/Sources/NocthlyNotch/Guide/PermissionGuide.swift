import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What is being asked for now, for whoever follows `PermissionCenter`.
public nonisolated struct GuideStage: Equatable, Sendable {
    public var kind: PermissionKind
    public var phase: PermissionPhase

    public init(kind: PermissionKind, phase: PermissionPhase) {
        self.kind = kind
        self.phase = phase
    }

    /// `nil` when nothing is.
    @MainActor public init?(_ center: PermissionCenter) {
        guard let kind = center.request?.current else { return nil }
        self.init(kind: kind, phase: center.phase(of: kind))
    }
}

/// Takes the person through what only macOS can ask. The panel folds away from its questions, a card stands beside
/// System Settings until the switch is on, and then the panel comes back to where it was.
///
/// Nothing runs while no permission is being asked for.
public final class PermissionGuide {
    private let notch: NotchModel
    private let center: PermissionCenter
    private let settings: SettingsStore
    private let factory: StealthWindowFactory
    private let screen: () -> NSScreen?

    private let card = GuideCardModel()
    private var window: StealthWindow?
    private var eyes = GuideEyes()
    private var kind: PermissionKind?
    /// What was open when macOS began to ask.
    private var returning: NotchRoute?
    private var wasPinned = false
    /// As counted when the panel folded away. More of them mean that the person came to it and left.
    private var openings = 0
    private var didDecline = false
    private var folding: Task<Void, Never>?
    private var following: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private var dragging: Any?
    private var isDragging = false
    /// Until then the window is on its way and is left alone.
    private var landsAt: TimeInterval = 0
    /// Cuts the wait for the next look short.
    private var wake: CheckedContinuation<Void, Never>?

    /// macOS answers for a question it asked before at once. Only one that stays needs the room.
    private static let hesitation: Duration = .milliseconds(140)
    private static let flight: TimeInterval = 0.4
    /// To see the tick.
    private static let applause: Duration = .milliseconds(750)

    /// - Parameter screen: where the notch is.
    public init(
        notch: NotchModel, center: PermissionCenter, settings: SettingsStore, factory: StealthWindowFactory,
        screen: @escaping () -> NSScreen?
    ) {
        self.notch = notch
        self.center = center
        self.settings = settings
        self.factory = factory
        self.screen = screen
    }

    /// Where to open the panel when the app starts, if macOS closed it in the middle of this.
    public func takeReturn() -> NotchRoute? { GuideReturn.take() }

    /// Call it with every change of `GuideStage(center)`.
    public func update(_ stage: GuideStage?) {
        guard let stage else { return finish() }
        if ending != nil { cutShort() }
        if kind == nil { didDecline = false }
        kind = stage.kind
        switch stage.phase {
        case .asking:
            guard folding == nil else { return fold(onlyIfFolded: true) }
            folding = Task { [weak self] in
                do { try await Task.sleep(for: Self.hesitation) } catch { return }
                self?.fold()
            }
        case .waiting:
            fold()
            if stage.kind == .screenRecording, let returning { GuideReturn.save(GuideReturn(returning, at: .now)) }
            standBy(for: stage.kind)
        case .idle, .granted, .blocked:
            break
        }
    }

    /// Everything goes at once, and nothing comes back by itself.
    public func vanish() {
        returning = nil
        guard kind != nil else {
            // Only the tick was still there.
            guard ending != nil else { return }
            cutShort()
            return comeBack(false)
        }
        center.stopWaiting()
        stopFollowing()
        window?.hide()
        card.isOut = false
    }

    // MARK: - The panel

    private func fold(onlyIfFolded: Bool = false) {
        let wasFolded = notch.state.permission != nil
        guard let kind, !onlyIfFolded || wasFolded else { return }
        notch.send(.permission(kind))
        // Someone who opened the panel again meanwhile wants to see it.
        guard !wasFolded, case .expanded(let route) = notch.state.phase else { return }
        returning = route
        wasPinned = notch.isPinned
        openings = notch.openings
        notch.send(.close)
    }

    private func finish() {
        folding?.cancel()
        folding = nil
        guard let kind else { return }
        self.kind = nil
        let phase = center.phase(of: kind)
        if phase != .blocked(.needsReopening) { GuideReturn.save(nil) }
        // Someone who walked away to another app gets no panel over it. The first run has nowhere else to be.
        let comesBack = phase.isGranted || phase == .blocked(.needsReopening) || didDecline || following == nil || returning == .onboarding
        let wasOut = card.isOut
        stopFollowing()
        ending = Task { [weak self] in
            if wasOut { await self?.putAway(isGranted: phase.isGranted) }
            guard !Task.isCancelled else { return }
            self?.ending = nil
            self?.comeBack(comesBack)
        }
    }

    /// The next permission is already being asked for.
    private func cutShort() {
        ending?.cancel()
        ending = nil
        window?.close()
        window = nil
        card.isOut = false
        card.isGranted = false
    }

    private func comeBack(_ comesBack: Bool) {
        if comesBack, let returning, !notch.state.isExpanded, notch.openings == openings {
            notch.send(.open(returning))
            notch.isPinned = wasPinned
        }
        notch.send(.permission(nil))
        returning = nil
    }

    // MARK: - The card

    private func standBy(for kind: PermissionKind) {
        card.kind = kind
        card.isGranted = false
        card.hint = .none
        card.needsAdministrator = !Self.isAdministrator
        card.path = Self.unusualPath
        guard following == nil else { return }
        dragging = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.pointer(isDragging: event.type == .leftMouseDragged)
        }
        following = Task { [weak self] in
            var tracker = GuideTracker()
            while !Task.isCancelled {
                guard let pause = self?.look(&tracker) else { return }
                await self?.rest(pause)
            }
        }
    }

    private func pointer(isDragging: Bool) {
        self.isDragging = isDragging
        if isDragging { wakeUp() }
    }

    /// - Returns: how long until the next look.
    private func look(_ tracker: inout GuideTracker) -> TimeInterval {
        let now = ProcessInfo.processInfo.systemUptime
        let isQuick = tracker.pause(isDragging: isDragging, now: now) == GuideTracker.moving
        let sight = eyes.look(isQuick: isQuick)
        switch tracker.look(at: sight.window, isPrivate: sight.isPrivate, now: now) {
        case .stay: break
        case .hide: card.isOut = false
        case .stand(let settings): stand(beside: settings, now: now)
        }
        let hint = GuideHint.after(tracker.shown)
        if card.hint != hint { card.hint = hint }
        return tracker.pause(isDragging: isDragging, now: now)
    }

    private func rest(_ pause: TimeInterval) async {
        let clock = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(pause)) } catch { return }
            self?.wakeUp()
        }
        await withCheckedContinuation { wake = $0 }
        clock.cancel()
    }

    private func wakeUp() {
        wake?.resume()
        wake = nil
    }

    private func stand(beside settings: CGRect, now: TimeInterval) {
        let areas = NSScreen.screens.map(\.visibleFrame)
        guard let area = GuideGeometry.screen(of: settings, among: areas) else { return }
        let place = GuideGeometry.place(GuideCard.size, beside: settings, in: area)
        let frame = place.card.insetBy(dx: -GuideCard.margin, dy: -GuideCard.margin)
        if card.side != place.side { card.side = place.side }
        guard card.isOut else { return flyOut(to: frame, now: now) }
        guard now >= landsAt, let panel = window?.panel, panel.frame != frame else { return }
        panel.setFrame(frame, display: true)
    }

    /// Out of the notch, growing on the way.
    private func flyOut(to frame: CGRect, now: TimeInterval) {
        let window = window ?? make(frame)
        self.window = window
        landsAt = now + Self.flight
        // Coming back after a password it is already there.
        let isNear = window.panel.isVisible
        window.panel.setFrame(isStill || isNear ? frame : nest, display: false)
        window.show()
        card.isOut = true
        if !isStill, !isNear { move(window.panel, to: frame) }
    }

    private func putAway(isGranted: Bool) async {
        if isGranted {
            card.isGranted = true
            do { try await Task.sleep(for: Self.applause) } catch { return }
        }
        guard let panel = window?.panel else { return }
        card.isOut = false
        if !isStill { move(panel, to: nest) }
        try? await Task.sleep(for: .seconds(Self.flight))
        guard !Task.isCancelled else { return }
        window?.close()
        window = nil
        card.isGranted = false
    }

    private func move(_ panel: NSPanel, to frame: CGRect) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.flight
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            panel.animator().setFrame(frame, display: true)
        }
    }

    private func make(_ frame: CGRect) -> StealthWindow {
        let window = factory.makeGuide(frame: frame)
        window.setContent(GuideContent(
            card: card, settings: settings, onCopy: Self.copy,
            onLater: { [weak self] in
                self?.didDecline = true
                self?.center.stopWaiting()
            }
        ))
        return window
    }

    private func stopFollowing() {
        following?.cancel()
        following = nil
        wakeUp()
        if let dragging { NSEvent.removeMonitor(dragging) }
        dragging = nil
        isDragging = false
        eyes = GuideEyes()
    }

    /// The notch, where the card lives while it is not needed.
    private var nest: CGRect {
        let screen = (screen() ?? NSScreen.main)?.frame ?? .zero
        let notch = CGRect(
            x: screen.midX - notch.notchSize.width / 2, y: screen.maxY - notch.notchSize.height,
            width: notch.notchSize.width, height: notch.notchSize.height
        )
        let margin = 2 * GuideCard.margin
        return GuideGeometry.nest(CGSize(width: GuideCard.size.width + margin, height: GuideCard.size.height + margin), notch: notch)
    }

    /// Less motion: it only fades in and out where it stands.
    private var isStill: Bool { settings.settings.appearance.reducesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: - This Mac

    /// Whether the person can turn the switch on with their own password.
    private static var isAdministrator: Bool {
        var groups = [gid_t](repeating: 0, count: Int(max(getgroups(0, nil), 0)))
        let count = getgroups(Int32(groups.count), &groups)
        // 80 is the group "admin" on every Mac.
        return groups.prefix(Int(max(count, 0))).contains(80)
    }

    /// `nil` in the folder of applications, where everybody looks first.
    private static var unusualPath: String? {
        let path = Bundle.main.bundleURL.path(percentEncoded: false)
        return path.hasPrefix("/Applications/") ? nil : path
    }

    private static func copy(_ path: String) {
        NSPasteboard.general.write { $0.setString(path, forType: .string) }
    }
}

/// The card with the look and the language of the app.
private struct GuideContent: View {
    let card: GuideCardModel
    let settings: SettingsStore
    let onCopy: @MainActor (String) -> Void
    let onLater: @MainActor () -> Void

    var body: some View {
        GuideCard(model: card, onCopy: onCopy, onLater: onLater)
            .nocthlyEnvironment(reducesMotion: settings.settings.appearance.reducesMotion)
            .id(settings.settings.general.language)
    }
}
