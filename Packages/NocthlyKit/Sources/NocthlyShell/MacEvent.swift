import AppKit

/// What the Mac tells that changes when, or whether, the person can be told something.
nonisolated enum MacEvent: Sendable {
    enum Absence: Hashable, Sendable { case screenOff, locked }
    /// It woke up, the day turned or the clock was set.
    case timeMoved
    case away(Absence)
    case back(Absence)

    @MainActor static func stream() -> AsyncStream<MacEvent> {
        AsyncStream { continuation in
            func listen(_ center: NotificationCenter, _ name: Notification.Name, _ event: MacEvent) -> Task<Void, Never> {
                Task { for await _ in center.notifications(named: name).map({ _ in }) { continuation.yield(event) } }
            }
            let mac = NSWorkspace.shared.notificationCenter, session = DistributedNotificationCenter.default()
            let tasks = [
                listen(mac, NSWorkspace.didWakeNotification, .timeMoved),
                listen(.default, .NSCalendarDayChanged, .timeMoved),
                listen(.default, .NSSystemClockDidChange, .timeMoved),
                listen(mac, NSWorkspace.screensDidSleepNotification, .away(.screenOff)),
                listen(mac, NSWorkspace.screensDidWakeNotification, .back(.screenOff)),
                // Not documented. Without them a notice may leave behind the lock screen, and nothing else.
                listen(session, .init("com.apple.screenIsLocked"), .away(.locked)),
                listen(session, .init("com.apple.screenIsUnlocked"), .back(.locked)),
            ]
            continuation.onTermination = { _ in for task in tasks { task.cancel() } }
        }
    }
}
