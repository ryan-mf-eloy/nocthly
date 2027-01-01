import Foundation
import MCP
import NocthlyCore

/// A server that answered, and its tools.
struct ServerSession: Sendable {
    /// Per request. A tool that reports progress may take longer, up to `callLimit`.
    static let callTimeout: Duration = .seconds(300)
    static let callLimit: Duration = .seconds(1800)
    static let listTimeout: Duration = .seconds(60)
    private static let pageLimit = 50
    private static let toolLimit = 1000

    let client: Client
    private let link: ServerLink

    /// Connects over `link`, and closes it when that fails.
    static func open(
        _ link: ServerLink, clientVersion: String, onToolsChanged: @escaping @Sendable () async -> Void
    ) async throws -> (session: ServerSession, tools: [ServerTool]) {
        let client = Client(
            name: "Nocthly", version: clientVersion, capabilities: [.ui],
            configuration: [
                // `npx` may have to download the server first.
                .automatic, .tasks, .connectTimeout(link.isLocalProgram ? .seconds(90) : .seconds(30)),
                .requestTimeout(RequestTimeout(callTimeout, resetsOnProgress: true, maximumTotalDuration: callLimit)),
            ]
        )
        let session = ServerSession(client: client, link: link)
        do {
            await client.addNotificationHandler(for: ToolListChangedNotification.self) { _ in await onToolsChanged() }
            try await link.prepare()
            _ = try await client.connect(transport: link.transport)
            let tools = try await session.listTools()
            link.settle()
            return (session, tools)
        } catch {
            let explained = error is CancellationError ? error : await link.explain(error)
            await session.close()
            throw explained
        }
    }

    func listTools() async throws -> [ServerTool] {
        // Some servers only offer resources or prompts.
        guard await client.connectionInfo?.capabilities.tools != nil else { return [] }
        let client = client
        return try await Client.withTimeout(Self.listTimeout) {
            var tools: [ServerTool] = []
            var cursor: String?
            for _ in 0..<Self.pageLimit {
                let page = try await client.listTools(cursor: cursor)
                tools += page.tools.map(ServerTool.init)
                guard let next = page.nextCursor, next != cursor, tools.count < Self.toolLimit else { break }
                cursor = next
            }
            var names: Set<String> = []
            return tools.prefix(Self.toolLimit).filter { names.insert($0.name).inserted }
        }
    }

    func call(_ tool: String, arguments: [String: Value]) async throws -> CallTool.Result {
        try await client.callTool(name: tool, arguments: arguments, meta: Metadata(progressToken: .random))
    }

    /// Whose account this is, as the service says. `nil` when it does not say, or not in time: it is never worth a failure.
    func account(_ lookup: AccountLookup, tools: [ServerTool]) async -> String? {
        let client = client, link = link
        return try? await Client.withTimeout(.seconds(10)) {
            switch lookup.way {
            case .page(let page):
                guard let data = try await link.read?(page) else { return nil }
                return lookup.account(in: String(decoding: data, as: UTF8.self))
            case .tool(let name, let arguments):
                guard tools.contains(where: { $0.name == name && $0.annotated != .destructive }) else { return nil }
                let result = ToolResult(callID: "", try await client.callTool(name: name, arguments: (arguments.objectValue ?? [:]).mapValues(Value.init)))
                guard !result.isError else { return nil }
                return lookup.account(in: result.structured?.jsonString ?? result.text)
            }
        }
    }

    func waitUntilClosed() async -> (any Error)? {
        // The wait itself ignores cancellation.
        await withTaskCancellationHandler {
            do {
                try await client.waitUntilDisconnected()
                return nil
            } catch {
                return error
            }
        } onCancel: { [client] in
            Task { await client.disconnect() }
        }
    }

    func explain(_ error: any Error) async -> any Error { await link.explain(error) }

    func close() async {
        await client.disconnect()
        await link.close()
    }
}

/// Why a connection failed: whether to try again, and what to say.
struct ConnectionFailure: Sendable {
    let error: any Error
    let canRetry: Bool
    let needsSignIn: Bool

    init(_ error: any Error) {
        let error = Self.underlying(error)
        self.error = error
        var needsSignIn = false
        canRetry = switch error {
        case let error as ConnectionError:
            switch error {
            case .processFailed, .launchFailed: true
            default: false
            }
        case let error as OAuthAuthorizationError:
            error.code == .metadataUnavailable
        case let error as HTTPStatusError:
            error.isSessionExpired || error.statusCode == 408 || error.statusCode == 429 || error.statusCode >= 500
        case let error as MCPError:
            switch error {
            case .connectionClosed, .transportError, .notConnected, .internalError: true
            default: false
            }
        case let error as URLError:
            ![.cancelled, .serverCertificateUntrusted, .badURL, .unsupportedURL, .appTransportSecurityRequiresSecureConnection]
                .contains(error.code)
        default:
            true
        }
        switch error as? ConnectionError {
        case .signInRequired, .accountInUse: needsSignIn = true
        default: break
        }
        if (error as? HTTPStatusError)?.statusCode == 401 { needsSignIn = true }
        self.needsSignIn = needsSignIn
    }

    /// The transport is gone, as opposed to a server that answered with an error.
    var isBrokenLink: Bool {
        switch error {
        case is URLError: true
        case let error as HTTPStatusError: error.isSessionExpired
        case let error as MCPError:
            switch error {
            case .connectionClosed, .notConnected, .transportError: true
            default: false
            }
        default: false
        }
    }

    /// The call may have reached the service, and only its answer did not come back.
    var mayHaveArrived: Bool {
        switch error {
        case let error as URLError:
            ![.notConnectedToInternet, .dataNotAllowed, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .secureConnectionFailed].contains(error.code)
        case let error as HTTPStatusError: error.statusCode >= 500 && error.statusCode != 503
        case let error as MCPError:
            switch error {
            case .connectionClosed, .transportError: true
            default: false
            }
        case is DecodingError: true
        default: false
        }
    }

    private static func underlying(_ error: any Error) -> any Error {
        var error = error
        while case .transportError(let inner)? = error as? MCPError { error = inner }
        return error
    }

    /// What was being done when it failed. The same number says that there is no server, or only that there is no such event.
    enum Moment { case connecting, calling }

    /// For the person. Of what the server wrote only its reason is shown, without anything that looks like a key.
    func message(auth: ConnectionAuth, during moment: Moment = .connecting) -> String {
        if let reason { return Self.known(reason) ?? L("O serviço recusou: \(reason)", "The service refused: \(reason)") }
        if moment == .calling, let message = callMessage { return message }
        switch error {
        case let error as ConnectionError:
            return error.errorDescription ?? ""
        case let error as HTTPStatusError:
            switch error.statusCode {
            case 401:
                return switch auth {
                case .header:
                    L("O servidor recusou a chave. Confira se ela está certa.", "The server refused the key. Check that it is right.")
                case .none: L("O servidor pede login.", "The server asks for a sign-in.")
                // It has one, which no longer counts.
                case .oauth, .oauthClient: ConnectionError.signInRequired.errorDescription ?? ""
                }
            case 403: return L("Sua conta não tem acesso a este servidor.", "Your account has no access to this server.")
            case 404: return L("Não há um servidor MCP neste endereço.", "There is no MCP server at this address.")
            case 429: return L("O servidor pediu para esperar. Tente daqui a pouco.", "The server asked to wait. Try again shortly.")
            default:
                return L("O servidor respondeu com o erro \(error.statusCode).", "The server answered with error \(error.statusCode).")
            }
        case is SecretsClosed:
            return error.localizedDescription
        case is RequestTimeoutError:
            return L("O servidor não respondeu a tempo.", "The server did not answer in time.")
        case let error as OAuthAuthorizationError:
            return signInMessage(error, auth: auth)
        case let error as URLError:
            return networkMessage(error)
        case let error as MCPError:
            switch error {
            case .connectionClosed, .notConnected: return L("A conexão foi encerrada.", "The connection was closed.")
            case .unsupportedProtocolVersion:
                return L("Este servidor usa uma versão do MCP que o Nocthly não fala.",
                         "This server uses an MCP version Nocthly does not speak.")
            default: return L("O servidor não respondeu como um servidor MCP.", "The server did not answer like an MCP server.")
            }
        default:
            return L("Não foi possível conectar.", "Could not connect.")
        }
    }

    /// What the server itself says.
    private var reason: String? {
        guard let error = error as? MCPError else { return nil }
        let text: String? = switch error {
        case .invalidParams(let detail), .invalidRequest(let detail), .internalError(let detail): detail
        case .serverError(_, let message, _): message
        default: nil
        }
        return text.flatMap(RefusalReader.tidy)
    }

    /// Refusals that ask for one step, in the words of the app.
    static func known(_ reason: String) -> String? {
        if reason.contains("has not been used in project") || reason.contains("SERVICE_DISABLED") {
            let page = reason.firstMatch(of: /https:\/\/console\.(developers|cloud)\.google\.com\/[\w\/.?=&%-]+/).map { " \($0.0)" } ?? ""
            return L("Falta ligar esta API no seu projeto do Google Cloud. Ligue, espere alguns minutos e tente de novo.\(page)",
                     "This API is not turned on in your Google Cloud project. Turn it on, wait a few minutes and try again.\(page)")
        }
        return nil
    }

    private var callMessage: String? {
        switch error {
        case let error as HTTPStatusError:
            switch error.statusCode {
            case 400, 422: L("O serviço não aceitou os dados do pedido.", "The service did not accept what was asked.")
            case 403: L("Esta conta não tem permissão para isso.", "This account is not allowed to do that.")
            case 404 where !error.isSessionExpired, 410: L("O serviço não encontrou o que foi pedido.", "The service did not find what was asked for.")
            case 409: L("O serviço diz que isso mudou enquanto isso. Olhe de novo e tente outra vez.",
                        "The service says it changed in the meantime. Look again and retry.")
            default: nil
            }
        case is DecodingError:
            L("O serviço respondeu de um jeito que o Nocthly não entendeu.",
              "The service answered in a way Nocthly did not understand.")
        case let error as MCPError:
            switch error {
            case .connectionClosed, .notConnected, .unsupportedProtocolVersion, .transportError: nil
            case .methodNotFound: L("O serviço não tem essa ação.", "The service does not have that action.")
            default: L("O serviço não conseguiu fazer o que foi pedido.", "The service could not do what was asked.")
            }
        default: nil
        }
    }

    private func signInMessage(_ error: OAuthAuthorizationError, auth: ConnectionAuth) -> String {
        // A service that is down says nothing about what it accepts.
        let isDown = error.statusCode.map { $0 >= 500 || $0 == 429 } ?? (error.code == .registrationRequestFailed)
        return switch error.code {
        case .metadataUnavailable,
            .registrationRequestFailed where isDown, .tokenRequestFailed where isDown:
            L("O serviço de login não respondeu.", "The sign-in service did not answer.")
        case .registrationInformationRequired, .registrationRequestFailed, .registrationResponseInvalid:
            L("Este servidor não aceita registro automático. Edite a conexão e informe o ID de um app OAuth seu.",
              "This server does not accept automatic registration. Edit the connection and enter the ID of your own OAuth app.")
        case .tokenRequestFailed where auth == .oauth:
            L("O login não foi aceito. Tente de novo.", "The sign-in was not accepted. Try again.")
        case .tokenRequestFailed:
            L("O login não foi aceito. Confira o ID e o segredo do cliente e tente de novo.",
              "The sign-in was not accepted. Check the client ID and secret and try again.")
        default:
            L("O login deste servidor não segue o padrão do MCP.", "This server's sign-in does not follow the MCP standard.")
        }
    }

    private func networkMessage(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            L("Sem conexão com a internet.", "No internet connection.")
        case .cannotConnectToHost:
            L("O servidor não está aberto. Se for um app deste Mac, abra-o e tente de novo.",
              "The server is not running. If it is an app on this Mac, open it and try again.")
        case .cannotFindHost, .dnsLookupFailed:
            L("O servidor não foi encontrado. Confira o endereço.", "The server was not found. Check the address.")
        case .appTransportSecurityRequiresSecureConnection:
            L("Fora da sua rede, o macOS só aceita endereços com https://.", "Outside your network, macOS only accepts https:// addresses.")
        case .timedOut: L("O servidor não respondeu a tempo.", "The server did not answer in time.")
        case .cancelled, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .secureConnectionFailed,
            .serverCertificateHasBadDate, .serverCertificateNotYetValid:
            L("O certificado do servidor não é confiável.", "The server's certificate is not trusted.")
        default: L("Não foi possível falar com o servidor.", "Could not reach the server.")
        }
    }
}
