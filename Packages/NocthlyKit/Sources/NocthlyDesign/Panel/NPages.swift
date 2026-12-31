import SwiftUI

/// Screens that lead to one another in the same place. Going in slides from the right, coming back from the left.
///
///     NPages(page, depth: page.depth) { page in
///         switch page { … }
///     }
public struct NPages<Page: Hashable, Content: View>: View {
    private let page: Page
    private let depth: Int
    private let content: (Page) -> Content
    @State private var way = PageWay()

    /// - Parameters:
    ///   - page: what identifies the screen. The state of the views is kept while it is the same.
    ///   - depth: 0 for the first screen, larger further in. Pages of equal depth fade into each other.
    public init(_ page: Page, depth: Int, @ViewBuilder content: @escaping (Page) -> Content) {
        self.page = page
        self.depth = depth
        self.content = content
    }

    public var body: some View {
        let _ = way.go(to: depth)
        ZStack {
            content(page)
                .id(page)
                .transition(.page(way))
        }
        .nAnimation(.page, value: page)
    }
}

/// The direction of the last step. Read while a page moves, so the one that leaves knows it too.
final class PageWay {
    private var depth: Int?
    private(set) var direction: CGFloat = 0

    func go(to new: Int) {
        guard new != depth else { return }
        direction = depth.map { CGFloat((new - $0).signum()) } ?? 0
        depth = new
    }
}

private struct PageStep: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    let way: PageWay
    /// 1 waits at the side it comes from, -1 has gone to the other one, 0 is in place.
    let side: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(side == 0 ? 1 : 0)
            .offset(x: reduceMotion ? 0 : side * way.direction * 36)
            .blur(radius: reduceMotion ? 0 : abs(side) * 6)
    }
}

extension AnyTransition {
    static func page(_ way: PageWay) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(active: PageStep(way: way, side: 1), identity: PageStep(way: way, side: 0)),
            removal: .modifier(active: PageStep(way: way, side: -1), identity: PageStep(way: way, side: 0))
        )
    }
}
