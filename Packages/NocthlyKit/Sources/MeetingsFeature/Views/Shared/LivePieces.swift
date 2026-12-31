import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Time since the meeting began. Ticks once a second, and only while it runs.
struct ElapsedTime: View {
    let meeting: Meeting
    let isRunning: Bool
    let clock: MeetingsClock
    var size: CGFloat = 13

    var body: some View {
        if isRunning, meeting.endedAt == nil {
            TimelineView(.periodic(from: meeting.startedAt, by: 1)) { _ in text(until: clock.now()) }
        } else {
            text(until: meeting.endedAt ?? clock.now())
        }
    }

    private func text(until end: Date) -> some View {
        let elapsed = end.timeIntervalSince(meeting.startedAt)
        return Text(MeetingText.stamp(elapsed))
            .font(NTheme.Fonts.number(size))
            .accessibilityLabel(L("Tempo de reunião", "Meeting time"))
            .accessibilityValue(MeetingText.duration(elapsed))
    }
}

/// The person's voice in the accent colour and everybody else's in white.
struct SourceWaveforms: View {
    let levels: LevelsModel
    var isActive = true
    var height: CGFloat = 16

    var body: some View {
        HStack(spacing: 6) {
            Waveform(level: isActive ? levels.me : 0, bars: 5, color: NTheme.accent, barWidth: 2.5)
                .accessibilityLabel(L("Seu microfone", "Your microphone"))
            Waveform(level: isActive ? levels.others : 0, bars: 5, color: NTheme.textPrimary, barWidth: 2.5)
                .accessibilityLabel(L("Som dos outros", "Sound of the others"))
        }
        .frame(height: height)
        .opacity(isActive ? 1 : 0.4)
    }
}
