import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Time since the meeting began. Ticks once a second, and only while it runs.
struct ElapsedTime: View {
    let meeting: Meeting
    let isRunning: Bool
    let clock: MeetingsClock
    var style = Style.normal

    enum Style { case normal, small, hero }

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
            .modifier(ClockStyle(style: style))
            .accessibilityLabel(L("Tempo de reunião", "Meeting time"))
            .accessibilityValue(MeetingText.duration(elapsed))
    }
}

private struct ClockStyle: ViewModifier {
    let style: ElapsedTime.Style

    func body(content: Content) -> some View {
        switch style {
        case .normal: content.font(NTheme.Fonts.number(12.5))
        case .small: content.font(NTheme.Fonts.number(12))
        case .hero: content.nText(.hero, NTheme.textPrimary).monospacedDigit()
        }
    }
}

/// The person's voice in the accent colour and everybody else's in white.
struct SourceWaveforms: View {
    let levels: LevelsModel
    var isActive = true
    var height: CGFloat = 14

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
