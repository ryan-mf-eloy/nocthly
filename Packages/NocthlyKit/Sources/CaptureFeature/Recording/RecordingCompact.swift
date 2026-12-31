import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Left of the closed notch while something is being recorded: a red dot and the time.
///
/// The dot does not pulse: an animation that never ends would keep the graphics chip awake for hours.
public struct RecordingCompactLeading: View {
    private let startedAt: Date

    public init(startedAt: Date) { self.startedAt = startedAt }

    public var body: some View {
        HStack(spacing: 5) {
            Circle().fill(Color.recording).frame(width: 7, height: 7)
            // The system updates it once a second and only while it can be seen.
            Text(timerInterval: CaptureText.elapsed(since: startedAt), countsDown: false)
                .font(NTheme.Fonts.number(11, weight: .semibold))
                .foregroundStyle(NTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.leading, 9)
        .padding(.trailing, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("Gravando a tela", "Recording the screen"))
    }
}

/// Right of the closed notch: stops the recording.
public struct RecordingCompactTrailing: View {
    private let isFinishing: Bool
    private let onStop: @MainActor () -> Void
    @State private var isHovered = false

    /// - Parameter isFinishing: the video is being saved. Shows it instead of the button.
    public init(isFinishing: Bool, onStop: @escaping @MainActor () -> Void) {
        self.isFinishing = isFinishing
        self.onStop = onStop
    }

    public var body: some View {
        ZStack {
            if isFinishing {
                NSpinner(size: 13).accessibilityLabel(L("Salvando a gravação", "Saving the recording"))
            } else {
                Button(action: onStop) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(.white)
                        .frame(width: 8, height: 8)
                        .frame(width: 34, height: 20)
                        .background(Color.recording.opacity(isHovered ? 1 : 0.86), in: Capsule())
                        .contentShape(Rectangle().inset(by: -6))
                }
                .buttonStyle(FadingPress())
                .onHover { isHovered = $0 }
                .animation(NMotion.hover, value: isHovered)
                .accessibilityLabel(L("Parar gravação", "Stop recording"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .nAnimation(.compact, value: isFinishing)
    }
}

extension Color {
    /// The red everyone reads as "recording".
    nonisolated static let recording = Color(red: 1, green: 0.27, blue: 0.23)
}
