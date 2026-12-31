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
        public var idleCPUPercent = 0.0
        public var idleMemoryMegabytes = 0.0
        public var idleSeconds = 0.0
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
            let expected = screen.minimumRefreshInterval
            let gaps = zip(stamps.dropFirst(), stamps).map { $0 - $1 }
            stopWatching()
            report.frames += gaps.count
            report.lateFrames += gaps.count { $0 > expected * 1.5 }
            report.longestFrameMilliseconds = max(report.longestFrameMilliseconds, (gaps.max() ?? 0) * 1000)
        }
        try? await Task.sleep(for: .seconds(3))
        let before = Self.processorSeconds()
        try? await Task.sleep(for: .seconds(idleSeconds))
        report.idleCPUPercent = (Self.processorSeconds() - before) / idleSeconds * 100
        report.idleSeconds = idleSeconds
        report.idleMemoryMegabytes = Self.memoryBytes() / 1_048_576
        return report
    }

    // MARK: Frames

    private func startWatching(_ screen: NSScreen) {
        stamps = []
        let link = screen.displayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopWatching() {
        link?.invalidate()
        link = nil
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
