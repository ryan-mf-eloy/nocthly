import NocthlyCore
import SwiftUI

/// The way back from a detail: the name of the place it goes to.
public struct NBack {
    let title: String
    let action: @MainActor () -> Void

    /// - Parameter title: the place, such as "Conexões", or "Voltar" where the way is a sequence.
    public init(_ title: String, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.action = action
    }
}

/// The first row of a screen, beside the camera housing: where you are at the left, what you can do at the right and
/// nothing in the middle, under the hardware.
public struct NPanelHeader<Leading: View, Trailing: View>: View {
    private let notch: NotchModel
    private let leading: Leading
    private let trailing: Trailing

    public init(
        _ notch: NotchModel, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.notch = notch
        self.leading = leading()
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: NTheme.Space.s) { leading }.frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: notch.notchSize.width + NTheme.Space.l, height: 1)
            HStack(spacing: NTheme.Space.xs) { trailing }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: max(notch.notchSize.height, 30))
        .padding(.top, NTheme.Space.xs)
    }
}

/// How far a header goes beyond the content on both sides. Icon buttons have room around the drawing, so the drawing is
/// what lines up with the content.
nonisolated let headerOverhang: CGFloat = 6

extension View {
    /// For what has a surface of its own at the right end of a header, such as a button with a title or a search field:
    /// that surface is then what lines up with the content.
    public func nHeaderEdge() -> some View { padding(.trailing, headerOverhang) }
}

/// A screen of the panel: the header in its place and the content below it, up to the edges.
///
/// The header is always the same: at the top level the name of the screen, in a detail the way back. The name of the
/// thing itself then belongs in the content, as its heading.
public struct NScreen<Actions: View, Accessory: View, Content: View>: View {
    private let notch: NotchModel
    private let title: String?
    private let back: NBack?
    private let accessory: Accessory
    private let actions: Actions
    private let content: Content

    /// - Parameters:
    ///   - title: the name of the screen. With `back` it is what comes after the way back, rarely needed.
    ///   - actions: icon buttons, at the right.
    ///   - accessory: before the title, e.g. the button that shows the history.
    ///   - content: gives itself the margins, normally `NTheme.Space.inset` at the sides, so lists can scroll to the edge.
    public init(
        _ notch: NotchModel, title: String? = nil, back: NBack? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }, @ViewBuilder accessory: () -> Accessory = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) {
        self.notch = notch
        self.title = title
        self.back = back
        self.accessory = accessory()
        self.actions = actions()
        self.content = content()
    }

    public var body: some View {
        VStack(spacing: 0) {
            NPanelHeader(notch) {
                // Icon buttons have room around the drawing already, and a long name of a project needs the rest.
                HStack(spacing: NTheme.Space.xs) {
                    if let back {
                        BackButton(back: back).transition(.opacity.combined(with: .offset(x: 10)))
                    }
                    accessory
                    if let title {
                        Text(title).nText(.title, NTheme.textPrimary).lineLimit(1).contentTransition(.opacity)
                            .padding(.leading, Accessory.self == EmptyView.self && back == nil ? headerOverhang : 0)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            } trailing: {
                actions
            }
            .padding(.horizontal, NTheme.Space.inset - headerOverhang)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .nAnimation(.page, value: back?.title)
        .modifier(WayBack(notch: notch, back: back))
    }
}

/// Tells the panel where back leads, so two fingers sideways do what the button does.
private struct WayBack: ViewModifier {
    @State private var id = UUID()
    let notch: NotchModel
    let back: NBack?

    func body(content: Content) -> some View {
        content
            .onAppear { tell() }
            .onChange(of: back?.title) { tell() }
            .onDisappear { notch.clearBack(id: id) }
    }

    private func tell() { notch.setBack(id: id, title: back?.title, action: back?.action) }
}

private struct BackButton: View {
    let back: NBack

    var body: some View {
        StatefulButton(action: back.action) {
            HStack(spacing: 3) {
                Image(systemName: "chevron.left").font(NTheme.Fonts.symbol(12, weight: .medium))
                Text(back.title).nText(.body).lineLimit(1)
            }
        } surface: { label, state in
            label
                .foregroundStyle(state.isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .padding(.leading, 5)
                .padding(.trailing, 10)
                .frame(height: NTheme.minimumTarget)
                .background(NTheme.textPrimary.opacity(state.isPressed ? 0.14 : state.isHovered ? 0.08 : 0), in: Capsule())
                .focusRing(state.isFocused, in: Capsule())
                .contentShape(Capsule())
                .nAnimation(.press, value: state)
        }
        .keyboardShortcut("[", modifiers: .command)
        .accessibilityLabel(L("Voltar para \(back.title)", "Back to \(back.title)"))
    }
}
