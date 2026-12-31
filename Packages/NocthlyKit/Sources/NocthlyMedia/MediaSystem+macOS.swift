#if os(macOS)
import AppKit
import CoreServices
import NocthlyCore

extension MediaSystem {
    static var live: MediaSystem {
        MediaSystem(
            ownID: Bundle.main.bundleIdentifier,
            name: { id in
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
                // In the language of the person. The Finder can be set to show the ending too.
                let name = FileManager.default.displayName(atPath: url.path)
                return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
            },
            isRunning: { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty },
            open: { id in
                let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.bundleURL
                guard let url = running ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
                // Also for one that is open: from an app in the background, `activate()` alone may be ignored, and this
                // brings back a window that was closed.
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            },
            events: {
                AsyncStream { continuation in
                    let observer = PlayerObserver { continuation.yield($0) }
                    observer.start()
                    continuation.onTermination = { _ in observer.stop() }
                }
            },
            permission: { id, asks in
                await withCheckedContinuation { continuation in
                    // It holds its thread for as long as the person takes to answer.
                    DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: permission(for: id, asks: asks)) }
                }
            },
            run: { await PlayerScript.run($0) },
            picture: { await SpotifyCover.load($0) }
        )
    }

    private static func permission(for id: String, asks: Bool) -> AutomationPermission {
        let target = NSAppleEventDescriptor(bundleIdentifier: id)
        let answer = withExtendedLifetime(target) {
            target.aeDesc.map { Int(AEDeterminePermissionToAutomateTarget($0, typeWildCard, typeWildCard, asks)) }
        }
        return switch answer {
        case Int(noErr): .granted
        case errAEEventNotPermitted: .denied
        case errAEEventWouldRequireUserConsent: .undecided
        default: .unknown
        }
    }
}

/// Hears what the players tell every app, and what macOS says of them. The notification centers belong to the main thread.
private final class PlayerObserver: NSObject, Sendable {
    private let tell: @Sendable (PlayerEvent) -> Void
    private let sounds: SoundWatch

    init(tell: @escaping @Sendable (PlayerEvent) -> Void) {
        self.tell = tell
        sounds = SoundWatch { tell(.sounded($0, $1)) }
    }

    func start() {
        sounds.start()
        DispatchQueue.main.async { [self] in
            for player in ScriptablePlayer.allCases {
                guard let announcement = player.announcement else { continue }
                // Without this macOS keeps them until the app is in front, which Nocthly never is.
                DistributedNotificationCenter.default().addObserver(
                    self, selector: #selector(playerSpoke), name: Notification.Name(announcement), object: nil,
                    suspensionBehavior: .deliverImmediately
                )
            }
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(appClosed), name: NSWorkspace.didTerminateApplicationNotification, object: nil
            )
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(appSwitched), name: NSWorkspace.didActivateApplicationNotification, object: nil
            )
        }
    }

    func stop() {
        sounds.stop()
        DispatchQueue.main.async { [self] in
            DistributedNotificationCenter.default().removeObserver(self)
            NSWorkspace.shared.notificationCenter.removeObserver(self)
        }
    }

    @objc private func playerSpoke(_ notification: Notification) {
        guard let player = ScriptablePlayer.allCases.first(where: { $0.announcement == notification.name.rawValue }),
              let news = PlayerAnnouncement(player, notification.userInfo ?? [:])
        else { return }
        tell(.announced(news))
    }

    @objc private func appSwitched(_ notification: Notification) { tell(.switchedApp) }

    @objc private func appClosed(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if let player = app?.bundleIdentifier.flatMap(ScriptablePlayer.init) { tell(.ended(player)) }
    }
}
#endif
