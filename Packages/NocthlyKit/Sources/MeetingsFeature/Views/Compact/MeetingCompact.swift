import Foundation
import NocthlyCore
import NocthlyDesign
import Observation
import SwiftUI

/// What the closed notch shows of a running meeting. Reads the meeting a few times per second and never faster.
@Observable
final class CompactModel {
    enum Trouble: Hashable {
        /// Nothing is heard any more, and the meeting goes on.
        case stopped
        /// It listens, but something is missing: a permission, the model, the disk.
        case warning
    }

    private(set) var isListening = false
    private(set) var trouble: Trouble?
    private(set) var level: Float = 0
    private(set) var meeting: Meeting?

    private static let interval: Duration = .milliseconds(250)

    func follow(_ control: any MeetingControlling) async {
        for await live in control.live() {
            receive(live)
            guard live != nil else { continue }
            // The stream only keeps the latest value, so waiting skips the ones in between.
            do { try await Task.sleep(for: Self.interval) } catch { return }
        }
    }

    func receive(_ live: LiveMeeting?) {
        let isListening = live?.status == .listening
        if isListening != self.isListening { self.isListening = isListening }
        let trouble = Self.trouble(of: live)
        if trouble != self.trouble { self.trouble = trouble }
        let level = isListening ? live?.levels.values.max() ?? 0 : 0
        if level != self.level { self.level = level }
        guard let meeting = live?.record.meeting else {
            if self.meeting != nil { self.meeting = nil }
            return
        }
        if meeting.id != self.meeting?.id || meeting.endedAt != self.meeting?.endedAt || meeting.startedAt != self.meeting?.startedAt {
            self.meeting = meeting
        }
    }

    private static func trouble(of live: LiveMeeting?) -> Trouble? {
        switch live?.status {
        case .failed: live?.record.meeting.endedAt == nil ? .stopped : nil
        case .listening: live?.warning == nil ? nil : .warning
        case .preparing, .finishing, nil: nil
        }
    }
}

/// Left ear: the sound of the meeting, and whether it needs the person.
public struct MeetingCompactLeading: View {
    @State private var model = CompactModel()
    private let services: AppServices

    public init(services: AppServices) { self.services = services }

    public var body: some View {
        HStack(spacing: 6) {
            if model.trouble != .stopped {
                Waveform(level: model.level, bars: 5, color: NTheme.accent, barWidth: 2.5)
                    .frame(height: 14)
                    .opacity(model.isListening ? 1 : 0.4)
            }
            if let trouble = model.trouble {
                Image(systemName: "exclamationmark.triangle.fill").font(NTheme.Fonts.symbol(11, weight: .semibold))
                    .foregroundStyle(trouble == .stopped ? NTheme.danger : NTheme.warning)
            }
        }
        .task { await model.follow(services.meetingControl) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var label: String {
        switch model.trouble {
        case .stopped: L("A escuta da reunião parou", "Listening to the meeting stopped")
        case .warning: L("Ouvindo a reunião, com um aviso", "Listening to the meeting, with a warning")
        case nil: model.isListening ? L("Ouvindo a reunião", "Listening to the meeting") : L("Reunião", "Meeting")
        }
    }
}

/// Right ear: how long it has been going.
public struct MeetingCompactTrailing: View {
    @State private var model = CompactModel()
    private let services: AppServices
    private let clock: MeetingsClock

    public init(services: AppServices) { self.init(services: services, clock: MeetingsClock()) }

    init(services: AppServices, clock: MeetingsClock) {
        self.services = services
        self.clock = clock
    }

    public var body: some View {
        // Holds its place while there is nothing to show, so that the task below exists.
        ZStack {
            Color.clear.frame(width: 1, height: 1)
            if let meeting = model.meeting {
                ElapsedTime(meeting: meeting, isRunning: model.isListening, clock: clock, style: .small)
                    .foregroundStyle(NTheme.textPrimary).fixedSize()
            }
        }
        .task { await model.follow(services.meetingControl) }
    }
}
