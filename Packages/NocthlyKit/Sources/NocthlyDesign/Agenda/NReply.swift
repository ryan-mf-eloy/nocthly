import NocthlyCore
import SwiftUI

/// Yes, maybe and no to an invitation, as three small notches on a line of their own. The click is the answer. The one
/// that was given takes the whole line and says it in words, and a click on it brings the others back.
///
///     NReply(event, in: services)
///
/// Where only the calendar itself can answer, it leads there. Where there is nothing to answer, it is not there.
public struct NReply: View {
    private let event: CalendarEvent
    private let services: AppServices
    private let isOpen: Bool

    /// - Parameter isOpen: with the three in sight from the start, whatever was answered.
    public init(_ event: CalendarEvent, in services: AppServices, isOpen: Bool = false) {
        self.event = event
        self.services = services
        self.isOpen = isOpen
    }

    /// Why the last answer did not get there, for a place where it can be read.
    public static func failure(of event: CalendarEvent, in services: AppServices) -> String? {
        services.calendarDesk?.failure(of: event)
    }

    public var body: some View {
        if let desk = services.calendarDesk, let reply = desk.reply(to: event) {
            ReplyNotches(reply: reply, paint: EventPaint(hex: event.colorHex), isSending: desk.isSending(event), isOpen: isOpen) {
                desk.answer($0, to: event)
            }
        } else if event.awaitsReply == true, let url = event.url {
            NButton(L("Responder", "Answer"), symbol: "calendar", size: .small) { services.system.open(url) }
                .nTooltip(L("No app Calendário", "In the Calendar app"))
                .accessibilityHint(L("Abre o app Calendário", "Opens the Calendar app"))
        }
    }
}

struct ReplyNotches: View {
    private static let choices: [EventReply] = [.accepted, .tentative, .declined]
    static let width: CGFloat = 96, gap: CGFloat = 3

    let reply: EventReply
    let paint: EventPaint
    let isSending: Bool
    let onAnswer: @MainActor (EventReply) -> Void
    @State private var isOpen: Bool

    init(reply: EventReply, paint: EventPaint, isSending: Bool, isOpen: Bool, onAnswer: @escaping @MainActor (EventReply) -> Void) {
        self.reply = reply
        self.paint = paint
        self.isSending = isSending
        self.onAnswer = onAnswer
        _isOpen = State(initialValue: isOpen)
    }

    var body: some View {
        let given = isOpen ? nil : Self.choices.firstIndex(of: reply)
        ZStack(alignment: .topLeading) {
            ForEach(Array(Self.choices.enumerated()), id: \.element) { index, choice in
                let isHidden = given != nil && given != index
                ReplyNotch(choice: choice, isGiven: reply == choice, isWide: given == index, isSending: isSending && reply == choice, paint: paint) {
                    press(choice)
                }
                .frame(width: isHidden ? 0 : given == index ? Self.width : side)
                .offset(x: offset(of: index, given: given))
                .opacity(isHidden ? 0 : 1)
                .allowsHitTesting(!isHidden)
                .accessibilityHidden(isHidden)
            }
            Rectangle().fill(NTheme.textPrimary.opacity(0.17)).frame(width: Self.width, height: 1).offset(y: -0.5).accessibilityHidden(true)
        }
        .frame(width: Self.width, height: ReplyNotch.height + ReplyNotch.drop, alignment: .topLeading)
        .contentShape(Rectangle())
        .onHover { if !$0, reply != .pending { isOpen = false } }
        .nAnimation(.compact, value: isOpen)
        .nAnimation(.compact, value: reply)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Sua resposta", "Your answer"))
    }

    private var side: CGFloat { (Self.width - 2 * Self.gap) / 3 }

    private func offset(of index: Int, given: Int?) -> CGFloat {
        guard let given else { return CGFloat(index) * (side + Self.gap) }
        return index > given ? Self.width : 0
    }

    /// The pointer never opens it: what comes under it would be answered by a click that was meant for something else.
    private func press(_ choice: EventReply) {
        guard isOpen || reply == .pending else { return isOpen = true }
        isOpen = false
        onAnswer(choice)
    }
}

private struct ReplyNotch: View {
    static let height: CGFloat = 22
    /// How much further it hangs under the pointer.
    static let drop: CGFloat = 3

    let choice: EventReply
    let isGiven: Bool
    let isWide: Bool
    let isSending: Bool
    let paint: EventPaint
    let action: @MainActor () -> Void

    var body: some View {
        StatefulButton(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(NTheme.Fonts.symbol(10.5, weight: .semibold))
                if isWide { Text(choice.words).nText(.captionStrong).lineLimit(1).fixedSize().nShimmer(isSending).transition(.opacity) }
            }
            .frame(maxWidth: .infinity, minHeight: Self.height)
        } surface: { label, state in
            label
                .foregroundStyle(ink(state.isHovered))
                .background(alignment: .top) { shape(state.isHovered) }
                .contentShape(Rectangle())
                .focusRing(state.isFocused, in: RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
                .nAnimation(.press, value: state)
        }
        .nTooltip(isWide ? L("Mudar a resposta", "Change the answer") : choice.words)
        .accessibilityLabel(choice.words)
        .accessibilityHint(isWide ? L("Mostra as outras respostas", "Shows the other answers") : "")
        .accessibilityAddTraits(isGiven ? .isSelected : [])
    }

    private var symbol: String {
        switch choice {
        case .accepted: "checkmark"
        case .tentative: "questionmark"
        case .declined, .pending: "xmark"
        }
    }

    /// As events are: solid when it is certain, dashed when it is not, and without colour when it is not going to be.
    @ViewBuilder
    private func shape(_ isHovered: Bool) -> some View {
        let notch = NotchShape(topRadius: 3, bottomRadius: 8), height = Self.height + (isHovered ? Self.drop : 0)
        switch (isGiven, choice) {
        case (true, .accepted):
            notch.fill(paint.solid.color).frame(height: height)
        case (true, .tentative):
            notch.fill(paint.tint.color.opacity(0.16))
                .overlay { notch.stroke(paint.tint.color.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) }
                .frame(height: height)
        default:
            notch.fill(NTheme.textPrimary.opacity(isGiven || isHovered ? 0.18 : 0.09)).frame(height: height)
        }
    }

    private func ink(_ isHovered: Bool) -> Color {
        switch (isGiven, choice) {
        case (true, .accepted): paint.ink.color
        case (true, .tentative): paint.tint.color
        default: isHovered || isGiven ? NTheme.textPrimary : NTheme.textSecondary
        }
    }
}

nonisolated extension EventReply {
    /// What the person says with it.
    var words: String {
        switch self {
        case .accepted: L("Vou", "Going")
        case .tentative: L("Talvez", "Maybe")
        case .declined: L("Não vou", "Not going")
        case .pending: L("Sem resposta", "No answer yet")
        }
    }
}
