import Accessibility
import NocthlyCore
import NocthlyDesign
import SwiftUI

nonisolated extension MeetingPeeks {
    /// "Launch review, in 10 min". For `EventNotice`.
    /// - Parameter minutes: how long until it begins.
    public static func coming(_ event: CalendarEvent, in minutes: Int) -> Peek {
        let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return Peek(
            symbol: "calendar", service: CallService.id(of: event),
            event: Peek.Event(colorHex: event.colorHex, joinURL: event.joinURL.flatMap { LinkPolicy.allows($0) ? $0 : nil }),
            title: title.isEmpty ? L("Sem título", "Untitled") : title, message: L("em \(minutes) min", "in \(minutes) min"),
            route: .meetings(meeting: nil)
        )
    }
}

/// An event that is coming, for the moment that the notch grows a little. It asks for nothing: the way into the call
/// only shows under the pointer.
public struct EventNotice: View {
    private let peek: Peek
    private let isPointedAt: Bool
    private let onOpen: @MainActor () -> Void
    private let onJoin: @MainActor (URL) -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    public init(peek: Peek, isPointedAt: Bool, onOpen: @escaping @MainActor () -> Void, onJoin: @escaping @MainActor (URL) -> Void) {
        self.peek = peek
        self.isPointedAt = isPointedAt
        self.onOpen = onOpen
        self.onJoin = onJoin
    }

    public var body: some View {
        let join = isPointedAt || isVoiceOverOn ? peek.event?.joinURL : nil
        HStack(spacing: NTheme.Space.s) {
            Button(action: onOpen) {
                HStack(spacing: NTheme.Space.s) {
                    mark
                    Text(peek.title).nText(.title, NTheme.textPrimary).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: NTheme.Space.s)
                    Text(peek.message).nText(.label, NTheme.textSecondary).monospacedDigit().fixedSize()
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(peek.title), \(peek.message)")
            .accessibilityHint(L("Abre as reuniões", "Opens the meetings"))
            if let join {
                NButton(L("Entrar", "Join"), kind: .primary, size: .small) { onJoin(join) }
                    .fixedSize()
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))
            }
        }
        .frame(height: NotchLayout.noticeLine)
        .padding(.horizontal, NTheme.Space.l)
        .padding(.bottom, NotchLayout.noticeLineInset)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .nAnimation(.control, value: join)
        .onAppear { AccessibilityNotification.Announcement("\(peek.title), \(peek.message)").post() }
    }

    @ViewBuilder private var mark: some View {
        if let service = peek.service {
            ServiceIcon(id: service, name: service, size: 18)
        } else {
            Capsule().fill(Color.readable(hex: peek.event?.colorHex ?? "")).frame(width: 4, height: 16)
        }
    }
}
