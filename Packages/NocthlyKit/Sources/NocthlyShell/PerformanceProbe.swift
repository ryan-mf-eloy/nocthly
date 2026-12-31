import AppKit
import Darwin
import NocthlyCore
import QuartzCore

/// The app measuring itself, for CI and for whoever wants the numbers of their own Mac. See `NOCTHLY_PERF`.
public final class PerformanceProbe: NSObject {
    public struct Report: Codable, Sendable {
        /// From the shortcut to the first frame that shows the change.
        public var openingMilliseconds: [Double] = []
        /// The longest time between two frames while the panel opens and closes.
        public var longestFrameMilliseconds = 0.0
        public var lateFrames = 0
        public var frames = 0
        /// The same while the person goes from one screen to the next, each one for the second time.
        public var tabLongestFrameMilliseconds = 0.0
        public var tabLateFrames = 0
        public var tabFrames = 0
        public var idleCPUPercent = 0.0
        public var idleMemoryMegabytes = 0.0
        public var idleSeconds = 0.0
        /// How two fingers over the closed notch were noticed meanwhile. See `NotchController.pullWatch`.
        public var pullWatch: [String] = []
    }

    /// What `Shell` says about it, asked while the notch rests.
    public var pullWatch: @MainActor () -> [String] = { [] }

    /// Only the time with the notch closed, with whatever is on: what is copied, what plays.
    public func rest(notch: NotchModel, seconds: Double = 30) async -> Report {
        var report = Report()
        // What starts with the app, such as looking at the folders and cleaning, is not rest.
        try? await Task.sleep(for: .seconds(25))
        await rest(notch, for: seconds, into: &report)
        return report
    }

    private var link: CADisplayLink?
    private var stamps: [CFTimeInterval] = []
    private var waiting: CheckedContinuation<CFTimeInterval, Never>?

    public func run(notch: NotchModel, on screen: NSScreen, openings: Int = 10, idleSeconds: Double = 30) async -> Report {
        var report = Report()
        notch.send(.close)
        try? await Task.sleep(for: .seconds(2))
        for _ in 0..<openings {
            startWatching(screen)
            _ = await nextFrame()
            let start = CACurrentMediaTime()
            notch.send(.open(.home))
            CATransaction.flush()
            report.openingMilliseconds.append((await nextFrame() - start) * 1000)
            try? await Task.sleep(for: .milliseconds(700))
            notch.send(.close)
            try? await Task.sleep(for: .milliseconds(700))
            let seen = finishWatching(screen)
            report.frames += seen.frames
            report.lateFrames += seen.late
            report.longestFrameMilliseconds = max(report.longestFrameMilliseconds, seen.longest)
        }
        for isWarm in [false, true] {
            for tab in NotchRoute.Tab.allCases {
                startWatching(screen)
                notch.send(.open(NotchRoute(tab: tab)))
                try? await Task.sleep(for: .milliseconds(600))
                let seen = finishWatching(screen)
                guard isWarm else { continue }
                report.tabFrames += seen.frames
                report.tabLateFrames += seen.late
                report.tabLongestFrameMilliseconds = max(report.tabLongestFrameMilliseconds, seen.longest)
            }
        }
        await rest(notch, for: idleSeconds, into: &report)
        return report
    }

    private func rest(_ notch: NotchModel, for seconds: Double, into report: inout Report) async {
        notch.send(.close)
        try? await Task.sleep(for: .seconds(3))
        let before = Self.processorSeconds()
        try? await Task.sleep(for: .seconds(seconds))
        report.idleCPUPercent = (Self.processorSeconds() - before) / seconds * 100
        report.idleSeconds = seconds
        report.pullWatch = pullWatch()
        report.idleMemoryMegabytes = Self.memoryBytes() / 1_048_576
    }

    // MARK: Frames

    private func startWatching(_ screen: NSScreen) {
        stamps = []
        let link = screen.displayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// - Returns: `longest` in milliseconds.
    private func finishWatching(_ screen: NSScreen) -> (frames: Int, late: Int, longest: Double) {
        link?.invalidate()
        link = nil
        let gaps = zip(stamps.dropFirst(), stamps).map { $0 - $1 }
        let expected = screen.minimumRefreshInterval
        return (gaps.count, gaps.count { $0 > expected * 1.5 }, (gaps.max() ?? 0) * 1000)
    }

    private func nextFrame() async -> CFTimeInterval { await withCheckedContinuation { waiting = $0 } }

    @objc private func frame(_ link: CADisplayLink) {
        stamps.append(link.timestamp)
        waiting?.resume(returning: link.targetTimestamp)
        waiting = nil
    }

    // MARK: Process

    private static func processorSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    /// What Activity Monitor shows as memory.
    private static func memoryBytes() -> Double {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? Double(info.ri_phys_footprint) : 0
    }
}
