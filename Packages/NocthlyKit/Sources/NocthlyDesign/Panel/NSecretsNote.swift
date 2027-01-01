import NocthlyCore
import SwiftUI

/// While the Mac keeps the secrets closed: why, and the button that makes it ask. Nothing otherwise.
public struct NSecretsNote: View {
    private let desk: SecretsDesk?

    public init(_ desk: SecretsDesk?) { self.desk = desk }

    public var body: some View {
        ZStack {
            if let desk, desk.isClosed {
                NBanner(
                    SecretsWords.title, message: SecretsWords.reason, actionTitle: desk.isAsking ? L("Esperando…", "Waiting…") : SecretsWords.button
                ) { Task { await desk.open() } }
                    .transition(.opacity)
            }
        }
        .nAnimation(.control, value: desk?.isClosed)
    }
}

public nonisolated enum SecretsWords {
    public static var title: String { L("Liberar as suas chaves", "Unlock your keys") }
    public static var reason: String {
        L("O Nocthly mudou de versão, e o Mac vai pedir a sua senha. Uma vez só.",
          "Nocthly has a new version, and the Mac will ask for your password. Only once.")
    }
    public static var button: String { L("Continuar", "Continue") }
}
