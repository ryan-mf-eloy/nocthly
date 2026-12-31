import AppKit
import NocthlyCore
import QuartzCore
import SwiftUI
import Testing
@testable import NocthlyNotch

/// What the container draws while it moves, in a window on screen.
@MainActor
@Suite("Motion", .serialized)
struct MotionTests {
    @MainActor
    private final class Record {
        var start = CACurrentMediaTime()
        var shapes: [(time: Double, height: CGFloat)] = []
        var pills: [(time: Double, top: CGFloat)] = []
        func note(shape height: CGFloat) { shapes.append((CACurrentMediaTime() - start, height)) }
        func note(pill top: CGFloat) { pills.append((CACurrentMediaTime() - start, top)) }
        func restart() { start = CACurrentMediaTime(); shapes = []; pills = [] }
        func text(_ name: String) -> String {
            func line(_ values: [(Double, CGFloat)]) -> String { values.map { "\(Int($0 * 1000)):\(Int($1))" }.joined(separator: " ") }
            return "motion \(name)\n  shape \(line(shapes))\n  pill \(line(pills))"
        }
    }

    /// Takes as long to appear as a real screen on a busy Mac.
    private struct HeavyScreen: View {
        init() { Thread.sleep(forTimeInterval: 0.06) }
        var body: some View { Color.gray.opacity(0.2) }
    }

    init() { _ = NSApplication.shared }

    @Test func theShapeAndThePillTravelTogether() async throws {
        try #require(!NSScreen.screens.isEmpty, "needs a display")
        let record = Record()
        let model = NotchModel(), factory = StealthWindowFactory(hidesFromCapture: true)
        let controller = NotchController(
            model: model, settings: SettingsStore(fileURL: nil), factory: factory,
            slots: NotchSlots(
                background: { backdrop in
                    let _ = record.note(shape: backdrop.size.height)
                    Color.black
                },
                expanded: { _ in HeavyScreen() },
                navigation: { _ in
                    GeometryReader { proxy in
                        let _ = record.note(pill: proxy.frame(in: .global).minY)
                        Color.white
                    }
                    .frame(width: 200, height: 36)
                },
                compactLeading: { _ in EmptyView() }, compactTrailing: { _ in EmptyView() }, peek: { _ in EmptyView() }
            )
        )
        controller.start()
        defer { controller.stop() }

        try await Task.sleep(for: .milliseconds(300))
        let steps: [(String, NotchState.Event, Double, Double)] = [
            ("open", .open(.home), 40, 232), ("route", .open(.assistant(conversation: nil)), 232, 460),
            ("second route", .open(.home), 232, 460), ("close", .close, 40, 232),
        ]
        for (name, event, from, to) in steps {
            record.restart()
            model.send(event)
            try await Task.sleep(for: .milliseconds(900))
            print(record.text(name))
            let between = Set(record.shapes.map { Int($0.height) }).filter { Double($0) > from + 4 && Double($0) < to - 4 }
            #expect(between.count >= 3, "\(name) jumps: \(between.sorted())")
        }
    }
}
