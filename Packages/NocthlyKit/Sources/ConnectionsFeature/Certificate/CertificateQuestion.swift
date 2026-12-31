import Foundation
import NocthlyCore
import NocthlyDesign
import Observation
import SwiftUI

/// Whether to trust a server on this Mac that vouches for itself, as the Obsidian plugin does.
public nonisolated struct CertificateQuestion: Hashable, Identifiable, Sendable {
    public var id: UUID
    /// The name the person gave to the connection.
    public var connectionName: String
    /// Host and port, e.g. "127.0.0.1:27124".
    public var address: String
    /// SHA-256 of the certificate, as pairs of digits.
    public var fingerprint: String
    /// Another certificate was trusted here before.
    public var isChange: Bool

    public init(id: UUID = UUID(), connectionName: String, address: String, fingerprint: String, isChange: Bool) {
        self.id = id
        self.connectionName = connectionName
        self.address = address
        self.fingerprint = fingerprint
        self.isChange = isChange
    }
}

/// Where questions about certificates wait for the person. The app keeps one, shows it over the panel with
/// `certificateQuestion(_:)`, and asks through it from the connection manager.
@Observable
public final class CertificateDesk {
    private struct Waiting {
        var question: CertificateQuestion
        var continuation: CheckedContinuation<Bool, Never>
    }

    private var waiting: [Waiting] = []
    private let timeout: Duration

    /// - Parameter timeout: a question nobody answers becomes a no.
    public init(timeout: Duration = .seconds(300)) { self.timeout = timeout }

    /// The question to show now.
    public var question: CertificateQuestion? { waiting.first?.question }

    /// Waits for the answer. No, when the task is cancelled or nobody answers.
    public func ask(_ question: CertificateQuestion) async -> Bool {
        let expiry = Task { [timeout, weak self] in
            try? await Task.sleep(for: timeout)
            if !Task.isCancelled { self?.answer(false, to: question.id) }
        }
        defer { expiry.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { return continuation.resume(returning: false) }
                waiting.append(Waiting(question: question, continuation: continuation))
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.answer(false, to: question.id) }
        }
    }

    public func answer(_ isTrusted: Bool, to id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.question.id == id }) else { return }
        waiting.remove(at: index).continuation.resume(returning: isTrusted)
    }
}

extension View {
    /// Shows the questions of `desk` over the whole panel. Put it on the content of the notch, inside
    /// `nocthlyEnvironment`.
    public func certificateQuestion(_ desk: CertificateDesk) -> some View {
        modifier(CertificateOverlay(desk: desk))
    }
}

private struct CertificateOverlay: ViewModifier {
    let desk: CertificateDesk
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .disabled(desk.question != nil)
            .overlay {
                if let question = desk.question {
                    ZStack {
                        NTheme.scrim.contentShape(Rectangle())
                        CertificateCard(question: question) { desk.answer($0, to: question.id) }
                            .id(question.id)
                            .padding(NTheme.Space.l)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                    }
                    .transition(.opacity)
                }
            }
            .nAnimation(.control, value: desk.question)
    }
}

/// The question itself: who, where, the fingerprint, and what saying yes means.
public struct CertificateCard: View {
    private let question: CertificateQuestion
    private let onAnswer: @MainActor (Bool) -> Void
    @State private var trusts: Bool
    @FocusState private var isFocused: Bool
    @Environment(\.nHasKeyboard) private var hasKeyboard

    public init(question: CertificateQuestion, onAnswer: @escaping @MainActor (Bool) -> Void) {
        self.question = question
        self.onAnswer = onAnswer
        // Return must not accept a certificate that changed.
        _trusts = State(initialValue: !question.isChange)
    }

    public var body: some View {
        VStack(spacing: NTheme.Space.l) {
            ServiceIcon(id: nil, name: question.connectionName, size: 34).accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title).nText(.heading, NTheme.textPrimary).accessibilityAddTraits(.isHeader)
                Text(explanation).nText(.body, NTheme.textSecondary).lineSpacing(2)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            fingerprint
            HStack(spacing: NTheme.Space.s) {
                NButton(L("Agora não", "Not now"), fillsWidth: true) { onAnswer(false) }
                    .focusRing(isFocused && hasKeyboard && !trusts, in: Capsule())
                NButton(L("Confiar", "Trust"), kind: question.isChange ? .danger : .primary, fillsWidth: true) { onAnswer(true) }
                    .focusRing(isFocused && hasKeyboard && trusts, in: Capsule())
            }
        }
        .padding(NTheme.Space.xl)
        .frame(width: 340)
        .floatingSurface(cornerRadius: NTheme.Radius.panel)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .tab, .return, .escape], phases: .down) { press in
            switch press.key {
            case .return: onAnswer(trusts)
            case .escape: onAnswer(false)
            default: trusts.toggle()
            }
            return .handled
        }
        .onExitCommand { onAnswer(false) }
        .task { isFocused = true }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onAnswer(false) }
    }

    /// To compare with what the app shows.
    private var fingerprint: some View {
        VStack(spacing: 6) {
            Text(revealed(question.address)).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
            Text(Self.lines(of: question.fingerprint))
                .nText(.code, question.isChange ? NTheme.warning : NTheme.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(L("Impressão digital do certificado", "Fingerprint of the certificate"))
                .accessibilityValue(question.fingerprint)
        }
    }

    private var title: String {
        question.isChange
            ? L("O certificado de \(question.connectionName) mudou", "The certificate of \(question.connectionName) changed")
            : L("Confiar em \(question.connectionName)?", "Trust \(question.connectionName)?")
    }

    private var explanation: String {
        question.isChange
            ? L("Só confie se você reinstalou o app: outro programa no lugar dele receberia sua chave.",
                "Only trust it if you reinstalled the app: another program in its place would get your key.")
            : L("Ele está neste Mac e usa um certificado próprio. O Nocthly só pergunta de novo se ele mudar.",
                "It is on this Mac and uses a certificate of its own. Nocthly only asks again if it changes.")
    }

    /// Eight pairs per line, so two fingerprints can be compared by eye.
    nonisolated static func lines(of fingerprint: String) -> String {
        let pairs = fingerprint.split(separator: ":")
        guard pairs.count > 8 else { return revealed(fingerprint) }
        return stride(from: 0, to: pairs.count, by: 8)
            .map { pairs[$0..<min($0 + 8, pairs.count)].joined(separator: " ") }
            .joined(separator: "\n")
    }
}
