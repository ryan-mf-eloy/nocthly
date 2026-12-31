import AppKit
import NocthlyCore
import NocthlyDemo
import NocthlyShell
import NocthlySystem
import Observation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let options = LaunchOptions()
    private var shell: Shell?
    private var live: LiveServices?
    private var tour: DemoTour?
    private var wakeObserver: (any NSObjectProtocol)?
    private var notesTask: Task<Void, Never>?
    private let probe = PerformanceProbe()
    private var didFinishTerminating = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            try launch()
        } catch {
            // Nothing works without a place to keep things in memory. macOS shows the crash report with this message.
            fatalError("Nocthly could not start: \(error)")
        }
    }

    private func launch() throws {
        let settings = SettingsStore(fileURL: options.isDemo ? nil : LiveServices.folder.appending(path: "settings.json"))
        if options.isDemo {
            settings.settings.general.didOnboard = true
            settings.settings.privacy.hidesFromCapture = !options.isVisibleToCapture
        }

        let foundation = ShellFoundation(settings: settings)
        let services: AppServices
        if options.isDemo {
            var demo = AppServices.demo()
            demo.system = foundation.actions
            services = demo
        } else {
            let live = try LiveServices(
                settings: settings, system: foundation.actions,
                confirmCertificate: { [weak foundation] in await foundation?.confirmCertificate($0) ?? false },
                currentDisplay: { [weak foundation] in await foundation?.currentDisplay() }
            )
            self.live = live
            services = live.services
            foundation.actions.onLaunchAtLogin = LoginItem.setEnabled
        }

        let shell = Shell(foundation, services: services, widget: live?.widget)
        if options.simulatesNotch { shell.simulatedHousing = CGSize(width: 190, height: 34) }
        self.shell = shell
        ShellAccess.shell = shell
        shell.start()

        if let live {
            live.start()
            if let notice = live.storageNotice {
                shell.notch.send(.show(Peek(
                    symbol: "externaldrive.badge.exclamationmark", title: L("Seus dados", "Your data"), message: notice, duration: nil
                )))
            }
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak live] _ in
                MainActor.assumeIsolated { live?.reconnect() }
            }
            // Notes edited in another app show up as soon as the person looks at them.
            notesTask = Task { [notch = shell.notch, weak live] in
                let isOpen = Observations { notch.state.isExpanded && notch.state.route.tab == .notes }
                for await isOpen in isOpen where isOpen { live?.syncNotes() }
            }
        }
        if options.hasTour {
            tour = DemoTour(shell)
            tour?.start()
        }
        if options.measures { measure(shell) }
    }

    /// Opening the app again, from the Finder or Spotlight, is another way in for whoever forgot the shortcut.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        shell?.open()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let live else {
            shell?.stop()
            return .terminateNow
        }
        Task {
            await shell?.finishWork()
            shell?.stop()
            await live.shutdown()
            finishTerminating()
        }
        // A meeting or a recording may still be writing, but neither macOS nor the person waits forever.
        Task {
            try? await Task.sleep(for: .seconds(8))
            finishTerminating()
        }
        return .terminateLater
    }

    private func finishTerminating() {
        guard !didFinishTerminating else { return }
        didFinishTerminating = true
        NSApplication.shared.reply(toApplicationShouldTerminate: true)
    }

    private func measure(_ shell: Shell) {
        guard let screen = NSScreen.screens.first else { return }
        Task {
            let report = await probe.run(notch: shell.notch, on: screen)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            if let line = try? encoder.encode(report) { FileHandle.standardOutput.write(line + Data("\n".utf8)) }
            // Not from inside a task: quitting waits for other tasks of the main actor, which could not run.
            RunLoop.main.perform { MainActor.assumeIsolated { NSApplication.shared.terminate(nil) } }
        }
    }
}
