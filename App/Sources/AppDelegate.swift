import AppKit
import NocthlyCore
import NocthlyDemo
import NocthlyShell
import NocthlySystem

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let options = LaunchOptions()
    private var shell: Shell?
    private var live: LiveServices?
    private var tour: DemoTour?
    private var wakeObserver: (any NSObjectProtocol)?
    private var notesTask: Task<Void, Never>?
    private var noticesTask: Task<Void, Never>?
    private let probe = PerformanceProbe()
    private var isTerminating = false
    private var didFinishTerminating = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !options.isDemo, let running = runningCopy { return handOver(to: running) }
        // Holding a key repeats it. The list of accents is a window of the system, which captures show.
        UserDefaults.standard.register(defaults: ["ApplePressAndHoldEnabled": false])
        do {
            try launch()
        } catch {
            // Nothing works without a place to keep things in memory. macOS shows the crash report with this message.
            fatalError("Nocthly could not start: \(error)")
        }
    }

    /// Another copy that was already open, e.g. one in Downloads and one in Applications. Two would answer the same
    /// shortcuts and write the same files.
    private var runningCopy: NSRunningApplication? {
        guard let identifier = Bundle.main.bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .first { $0 != .current && $0.isFinishedLaunching && !$0.isTerminated }
    }

    /// Opening an app that is already running makes it show its panel.
    private func handOver(to running: NSRunningApplication) {
        FileHandle.standardError.write(Data("Nocthly is already open.\n".utf8))
        guard let url = running.bundleURL else { return NSApplication.shared.terminate(nil) }
        Task {
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            NSApplication.shared.terminate(nil)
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
            foundation.actions.readLaunchAtLogin = { LoginItem.isEnabled }
            foundation.actions.onReopen = AppRelauncher.schedule
        }

        let shell = Shell(foundation, services: services, widget: live?.widget)
        if options.simulatesNotch { shell.simulatedHousing = CGSize(width: 190, height: 34) }
        self.shell = shell
        ShellAccess.shell = shell
        shell.start()

        if let live {
            live.start()
            noticesTask = Task { [notch = shell.notch, notices = live.notices] in
                for await notice in notices { notch.send(.show(notice)) }
            }
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak live] _ in
                MainActor.assumeIsolated { live?.reconnect() }
            }
            // Notes edited in another app show up as soon as the person looks at them.
            notesTask = follow({ [notch = shell.notch] in notch.state.isExpanded && notch.state.route.tab == .notes }) {
                [weak live] isOpen in if isOpen { live?.syncNotes() }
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
        // The person can ask again while the first request is still saving.
        if isTerminating { return .terminateLater }
        guard let live, let shell else {
            shell?.stop()
            return .terminateNow
        }
        guard shell.mayQuit() else { return .terminateCancel }
        isTerminating = true
        Task {
            await shell.finishWork()
            shell.stop()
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
        probe.pullWatch = { shell.pullWatch }
        Task {
            let report = options.measuresOnlyRest ? await probe.rest(notch: shell.notch) : await probe.run(notch: shell.notch, on: screen)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            if let line = try? encoder.encode(report) { FileHandle.standardOutput.write(line + Data("\n".utf8)) }
            shell.services.system.quit()
        }
    }
}
