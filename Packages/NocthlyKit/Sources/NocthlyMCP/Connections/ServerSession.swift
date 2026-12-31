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

    private static func underlying(_ error: any Error) -> any Error {
        var error = error
        while case .transportError(let inner)? = error as? MCPError { error = inner }
        return error
    }

    /// For the person. Bodies and headers of the server stay out of it: they can hold secrets.
    func message(auth: ConnectionAuth) -> String {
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
