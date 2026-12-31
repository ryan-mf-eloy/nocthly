import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The place of one app in a conversation: the page, or what happened to it.
struct AppWidgetView: View {
    let serviceName: String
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
        .clipShape(shape)
        .overlay { if session.hasBorder, session.stage == .shown { shape.strokeBorder(NTheme.line) } }
        .nAnimation(.route, value: height)
        .nAnimation(.control, value: session.stage)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { session.setWidth($0) }
        .task(id: attempt) { await session.run() }
        .nConfirm(
            isPresented: $session.isAsking, title: words.title, message: words.message, confirmTitle: words.confirm,
            onConfirm: { session.acceptQuestion() }
        )
    }

    @ViewBuilder private var page: some View {
        if let page = session.page {
            // The page takes its final size at once and is uncovered, so it does not lay itself out on every frame.
            AppPageView(page: page)
                .frame(height: session.pageHeight)
                .transaction { $0.animation = nil }
                .opacity(session.stage == .shown ? 1 : session.stage == .stuck ? 0.25 : 0)
                .allowsHitTesting(session.stage == .shown)
                .accessibilityHidden(session.stage != .shown)
        }
    }

    private var height: CGFloat {
        switch session.stage {
        case .shown: session.pageHeight
        case .loading: min(session.contentHeight, 120)
        case .stuck, .closed, .failed: 120
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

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
            message = L("O app de \(serviceName) quer abrir:", "The \(serviceName) app wants to open:")
                + "\n" + AppPolicy.preview(url.absoluteString, limit: 200)
            confirm = L("Abrir", "Open")
        case .message(let text):
            title = L("Mandar ao assistente?", "Send to the assistant?")
            message = L("O app de \(serviceName) escreveu por você:", "The \(serviceName) app wrote for you:")
                + "\n" + AppPolicy.preview(text, limit: AppPolicy.readableLength)
            confirm = AppPolicy.isReadable(text) ? L("Mandar", "Send") : L("Revisar", "Review")
        case nil: break
        }
    }
}

/// Everything that is not the page itself.
struct AppStageView: View {
    let stage: AppSession.Stage
    let onRetry: @MainActor () -> Void

    var body: some View {
        switch stage {
        case .shown:
            EmptyView()
        case .loading:
            NSpinner()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("Abrindo o app", "Opening the app"))
        case .stuck:
            notice(L("O app parou de responder.", "The app stopped responding."), nil, L("Recarregar", "Reload"))
        case .closed:
            notice(L("O app terminou.", "The app is done."), nil, L("Abrir de novo", "Open again"))
        case .failed(let reason):
            notice(
                reason == nil ? L("O app fechou sozinho.", "The app closed by itself.") : L("O app não abriu.", "The app did not open."),
                reason, L("Tentar de novo", "Try again")
            )
        }
    }

    private func notice(_ title: String, _ detail: String?, _ action: String) -> some View {
        VStack(spacing: NTheme.Space.s) {
            Text(title).font(NTheme.Fonts.label).foregroundStyle(NTheme.textPrimary)
            if let detail {
                Text(detail).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                    .lineLimit(2).multilineTextAlignment(.center)
            }
            NButton(action, size: .small, action: onRetry)
        }
        .padding(.horizontal, NTheme.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
