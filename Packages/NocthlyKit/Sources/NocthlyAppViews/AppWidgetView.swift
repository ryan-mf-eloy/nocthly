import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The place of one app in a conversation: the page, or what happened to it.
struct AppWidgetView: View {
    let serviceName: String
    @Environment(\.widgetProject) private var project
    @State private var session: AppSession
    @State private var attempt = 0

    /// `session` is only used the first time: the view keeps it while it exists.
    init(serviceName: String, session: AppSession) {
        self.serviceName = serviceName
        _session = State(initialValue: session)
    }

    var body: some View {
        ZStack(alignment: .top) {
            page
            AppStageView(stage: session.stage) { attempt += 1 }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .frame(height: height, alignment: .top)
        .clipped()
        .background { if session.stage == .shown { ground } }
        .nAnimation(.route, value: height)
        .nAnimation(.control, value: session.stage)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { session.setWidth($0) }
        .task(id: attempt) { await session.run() }
        .nConfirm(
            isPresented: $session.isAsking, title: words.title, message: words.message, confirmTitle: words.confirm,
            onConfirm: { session.acceptQuestion(in: project) }
        )
    }

    @ViewBuilder private var page: some View {
        if let page = session.page {
            // The page takes its final size at once and is uncovered, so it does not lay itself out on every frame.
            AppPageView(page: page)
                .frame(height: session.pageHeight)
                .transaction { $0.animation = nil }
                .opacity(session.stage == .shown ? 1 : 0)
                .allowsHitTesting(session.stage == .shown)
                .accessibilityHidden(session.stage != .shown)
        }
    }

    /// The page is black, like the panel. With the see-through background it would be a box: its edges melt instead.
    private var ground: some View {
        NTheme.panel.padding(-NTheme.Space.s).blur(radius: NTheme.Space.s).transition(.opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var height: CGFloat {
        switch session.stage {
        case .shown: session.pageHeight
        case .failed(.some): 52
        case .loading, .stuck, .closed, .failed: 36
        }
    }

    private var words: AppQuestionWords { AppQuestionWords(session.question, serviceName: serviceName) }
}

/// What the person reads before an app reaches outside.
struct AppQuestionWords: Equatable {
    var title = ""
    var message: String?
    var confirm = ""

    init(_ question: AppSession.Question?, serviceName: String) {
        switch question {
        case .link(let url):
            title = L("Abrir fora do Nocthly?", "Open outside Nocthly?")
            message = L("\(serviceName) quer abrir:", "The \(serviceName) app wants to open:")
                + "\n" + AppPolicy.preview(url.absoluteString, limit: 200)
            confirm = L("Abrir", "Open")
        case .message(let text):
            title = L("Mandar ao assistente?", "Send to the assistant?")
            message = L("\(serviceName) sugere:", "The \(serviceName) app suggests:")
                + "\n" + AppPolicy.preview(text, limit: AppPolicy.readableLength)
            confirm = AppPolicy.isReadable(text) ? L("Mandar", "Send") : L("Revisar", "Review")
        case nil: break
        }
    }
}

/// Everything that is not the page itself, on a line of the conversation.
struct AppStageView: View {
    let stage: AppSession.Stage
    let onRetry: @MainActor () -> Void

    var body: some View {
        switch stage {
        case .shown:
            EmptyView()
        case .loading:
            Opening()
        case .stuck:
            notice(L("O app parou de responder", "The app stopped responding"), nil, L("Recarregar", "Reload"))
        case .closed:
            notice(L("O app terminou", "The app has finished"), nil, L("Abrir de novo", "Open again"))
        case .failed(let reason):
            notice(
                reason == nil ? L("O app fechou sozinho", "The app closed by itself") : L("O app não abriu", "The app did not open"),
                reason, L("Tentar de novo", "Try again")
            )
        }
    }

    private func notice(_ title: String, _ detail: String?, _ action: String) -> some View {
        HStack(spacing: NTheme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).nText(.body, NTheme.textSecondary).lineLimit(1)
                if let detail { Text(detail).nText(.caption, NTheme.textTertiary).lineLimit(2) }
            }
            NButton(action, size: .small, action: onRetry)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }
}

/// Most apps are there before a word could be read, so it only shows up for the slow ones.
private struct Opening: View {
    @State private var isSlow = false

    var body: some View {
        Text(L("Abrindo", "Opening"))
            .nText(.body, NTheme.textSecondary)
            .nShimmer(isSlow)
            .opacity(isSlow ? 1 : 0)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .animation(NMotion.fade, value: isSlow)
            .task {
                try? await Task.sleep(for: .milliseconds(350))
                isSlow = !Task.isCancelled
            }
            .accessibilityLabel(L("Abrindo o app", "Opening the app"))
    }
}
