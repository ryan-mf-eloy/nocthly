import AppKit
import NocthlyCore

/// Checks on this very Mac whether hidden windows really stay out of screen captures.
///
/// Two small squares appear in a corner for a moment: one anyone can capture and, on top of it, one hidden
/// like the rest of the app. Both modern capture methods look at them.
public final class StealthProbe {
    private let factory: StealthWindowFactory
    private let store: StealthVerdictStore
    private var verdict: StealthVerdict
    private var running: Task<StealthVerdict, Never>?

    public init(factory: StealthWindowFactory, defaults: UserDefaults = .standard) {
        self.factory = factory
        store = StealthVerdictStore(defaults: defaults, build: Self.systemBuild)
        verdict = store.verdict ?? .inconclusive(.notChecked)
    }

    /// Last known result on this version of macOS.
    public var status: StealthStatus { factory.hidesFromCapture ? verdict.status : .off }

    /// Hiding is on, the result for this macOS build is unknown, and checking will not ask for permission.
    public var needsRun: Bool { factory.hidesFromCapture && store.verdict == nil && CGPreflightScreenCaptureAccess() }

    /// Never asks for the Screen Recording permission. Without it the result is inconclusive.
    @discardableResult
    public func run() async -> StealthStatus {
        guard factory.hidesFromCapture else { return .off }
        let task = running ?? Task { await measure() }
        running = task
        verdict = await task.value
        running = nil
        store.save(verdict)
        return status
    }

    private func measure() async -> StealthVerdict {
        guard CGPreflightScreenCaptureAccess() else { return .inconclusive(.noPermission) }
        guard let screen = NSScreen.screens.first else { return .inconclusive(.noDisplay) }

        let layout = StealthProbeLayout(screen: screen.frame, visible: screen.visibleFrame)
        let probes = factory.makeProbePair(control: layout.control, sentinel: layout.sentinel)
        for panel in [probes.control, probes.sentinel] {
            panel.orderFrontRegardless()
            panel.displayIfNeeded()
        }
        defer {
            probes.control.close()
            probes.sentinel.close()
        }
        // The window server needs a few frames before new windows are part of a capture.
        try? await Task.sleep(for: .milliseconds(300))

        let scale = screen.backingScaleFactor
        let target = StealthCaptureTarget(displayID: screen.displayID, rect: layout.capture, scale: scale)
        let observations = [await StealthCapture.screenshot(of: target), await StealthCapture.stream(of: target)]
        return .evaluate(
            observations,
            controlArea: layout.pixels(in: layout.control, scale: scale),
            sentinelArea: layout.pixels(in: layout.sentinel, scale: scale)
        )
    }

    /// e.g. "25F71". Every update changes it, and the version number alone would miss the betas.
    static var systemBuild: String {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &bytes, &size, nil, 0) == 0 else { return "unknown" }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
