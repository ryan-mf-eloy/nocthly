import Foundation
import MCP
import NocthlyCore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Figma's own MCP server only takes the apps in its catalogue, so this one runs here, over the API that any token of the
/// person opens. It looks like any other server to the rest of the app. https://developers.figma.com/docs/rest-api/
struct FigmaServer: Sendable {
    static let address = "https://api.figma.com/v1"
    /// Most of what the API says about a page is thrown away here, so it may be long.
    private static let byteLimit = 60 << 20

    private let token: String
    private let configuration: @Sendable () -> URLSessionConfiguration

    init(token: String, configuration: @escaping @Sendable () -> URLSessionConfiguration) {
        self.token = token
        self.configuration = configuration
    }

    static func isFor(_ config: ConnectionConfig) -> Bool {
        guard config.catalogID == "figma", case .http(let url) = config.transport, case .header = config.auth else { return false }
        return url.absoluteString == address
    }

    /// The server, already running, and the way to it.
    func link() -> ServerLink {
        let (client, server) = InMemoryTransport.makePair()
        let running = Task { [self] in
            try await NocthlyMCPServer(version: "1", list: { Self.tools }, call: { try await call($0) }).serve(server)
        }
        return ServerLink(transport: client, prepare: { try await checkKey() }, close: { running.cancel() })
    }

    /// A key that lacks the permission to say whose it is still serves for the rest.
    private func checkKey() async throws {
        do { _ = try await get("me") } catch Refusal.key { throw ConnectionError.signInRefused(nil) } catch is Refusal {}
    }

    // MARK: Tools

    private static func schema(_ properties: [String: JSONValue], required: [String]) -> JSONValue {
        ["type": "object", "properties": .object(properties), "required": .array(required.map { .string($0) })]
    }

    private static func text(_ description: String) -> JSONValue { ["type": "string", "description": .string(description)] }
    private static let file = text("Address of the file as in the browser, or its key.")
    private static let node = text("Id of the layer, such as 12:34. Not needed when the address has node-id.")

    static let tools = [
        ToolDescriptor(
            name: "whoami", title: "Who am I", description: "Whose Figma account this is.", inputSchema: schema([:], required: []), access: .read
        ),
        ToolDescriptor(
            name: "get_file", title: "Get file", description: "The pages of a Figma file and the frames of each. Start here, then use get_node or get_image.",
            inputSchema: schema(["file": file], required: ["file"]), access: .read
        ),
        ToolDescriptor(
            name: "get_node", title: "Get design",
            description: "What is inside a frame or layer: sizes, texts, colors, fonts and layout, to describe it or build it in code.",
            inputSchema: schema([
                "file": file, "node": node,
                "depth": ["type": "integer", "description": "How many levels of layers to read. Default 6.", "minimum": 1, "maximum": 20],
            ], required: ["file"]), access: .read
        ),
        ToolDescriptor(
            name: "get_image", title: "Get image", description: "A picture of a frame or layer.",
            inputSchema: schema(["file": file, "node": node], required: ["file"]), access: .read
        ),
        ToolDescriptor(
            name: "list_comments", title: "Comments", description: "The comments of a file, newest first.",
            inputSchema: schema([
                "file": file, "include_resolved": ["type": "boolean", "description": "Also the ones already resolved. Default false."],
            ], required: ["file"]), access: .read
        ),
        ToolDescriptor(
            name: "add_comment", title: "Comment", description: "Writes a comment in a file, on a layer of it, or in answer to another comment.",
            inputSchema: schema([
                "file": file, "message": text("The comment."), "node": node, "reply_to": text("Id of the comment to answer."),
            ], required: ["file", "message"]), access: .write
        ),
        ToolDescriptor(
            name: "list_team_files", title: "Files of a team", description: "The files in the projects of a team, newest first.",
            inputSchema: schema(["team": text("Address of the team's page in Figma, or its id.")], required: ["team"]), access: .read
        ),
    ]

    func call(_ call: ToolCall) async throws -> ToolResult {
        let arguments = call.arguments
        func place(needsNode: Bool = false) throws -> FigmaPlace {
            guard let place = FigmaPlace(arguments["file"]?.stringValue ?? "", node: arguments["node"]?.stringValue) else { throw Refusal.notAFile }
            guard !needsNode || place.node != nil else { throw Refusal.noNode }
            return place
        }
        switch call.name {
        case "whoami":
            let me = try await get("me")
            return answer(.object(["handle": me["handle"] ?? .null, "email": me["email"] ?? .null]), to: call)
        case "get_file": return answer(try await file(place()), to: call)
        case "get_node": return answer(try await node(place(needsNode: true), depth: arguments["depth"]?.intValue ?? 6), to: call)
        case "get_image": return try await image(place(needsNode: true), call)
        case "list_comments": return answer(try await comments(place(), all: arguments["include_resolved"]?.boolValue == true), to: call)
        case "add_comment": return answer(try await comment(place(), arguments), to: call)
        case "list_team_files": return answer(try await files(ofTeam: arguments["team"]?.stringValue ?? ""), to: call)
        default: throw ConnectionError.toolUnavailable(call.name)
        }
    }

    private func answer(_ value: JSONValue, to call: ToolCall) -> ToolResult {
        ToolResult(callID: call.id, content: [.text(value.jsonString)], structured: value)
    }

    // MARK: Reading

    private func file(_ place: FigmaPlace) async throws -> JSONValue {
        let found = try await get("files/\(place.file)", ["depth": "2"])
        var isCut = false
        var left = FigmaNode.limit
        let pages = (found["document"]?["children"]?.arrayValue ?? []).map { page -> JSONValue in
            let frames = (page["children"]?.arrayValue ?? []).filter { $0["visible"]?.boolValue != false }
            if frames.count > left { isCut = true }
            defer { left -= min(frames.count, left) }
            return [
                "id": page["id"] ?? .null, "name": page["name"] ?? .null,
                "frames": .array(frames.prefix(left).map { frame in
                    [
                        "id": frame["id"] ?? .null, "name": frame["name"] ?? .null, "type": frame["type"] ?? .null,
                        "url": .string(FigmaPlace.page(file: place.file, node: frame["id"]?.stringValue)),
                    ]
                }),
            ]
        }
        var made: [String: JSONValue] = [
            "name": found["name"] ?? .null, "lastModified": found["lastModified"] ?? .null, "url": .string(FigmaPlace.page(file: place.file)),
            "pages": .array(pages),
        ]
        if isCut { made["note"] = "There are more frames than these." }
        return .object(made)
    }

    private func node(_ place: FigmaPlace, depth: Int) async throws -> JSONValue {
        guard let id = place.node else { throw Refusal.noNode }
        let found = try await get("files/\(place.file)/nodes", ["ids": id, "depth": String(min(max(depth, 1), 20))])
        var reader = FigmaNode()
        guard let document = found["nodes"]?[id]?["document"], let brief = reader.brief(document) else { throw Refusal.notFound }
        var made: [String: JSONValue] = [
            "file": found["name"] ?? .null, "url": .string(FigmaPlace.page(file: place.file, node: id)), "design": brief,
        ]
        if reader.isCut { made["note"] = .string("Cut at \(FigmaNode.limit) layers. Read the inner ones with their own ids.") }
        return .object(made)
    }

    /// Figma makes the picture and says where it is. As sharp as fits in a conversation.
    private func image(_ place: FigmaPlace, _ call: ToolCall) async throws -> ToolResult {
        guard let id = place.node else { throw Refusal.noNode }
        for scale in ["2", "1", "0.5", "0.25"] {
            let found = try await get("images/\(place.file)", ["ids": id, "format": "png", "scale": scale])
            guard let text = found["images"]?[id]?.stringValue, let url = URL(string: text), url.scheme == "https" else { throw Refusal.notFound }
            // Whoever keeps the picture gets no key.
            let data = try await send(URLRequest(url: url, timeoutInterval: 60))
            guard data.count <= InlinePictures.byteLimit else { continue }
            let page = FigmaPlace.page(file: place.file, node: id)
            return ToolResult(callID: call.id, content: [.image(ImageAttachment(data: data, mimeType: "image/png")), .link(url: page, title: "Figma")])
        }
        throw Refusal.tooLarge
    }

    private func comments(_ place: FigmaPlace, all: Bool) async throws -> JSONValue {
        let found = try await get("files/\(place.file)/comments", ["as_md": "true"])["comments"]?.arrayValue ?? []
        // Only the first of a conversation says that it is resolved.
        let resolved = Set(found.filter { $0["resolved_at"]?.stringValue != nil }.compactMap { $0["id"]?.stringValue })
        let kept = found.filter { comment in
            all || !resolved.contains(comment["id"]?.stringValue ?? "") && !resolved.contains(comment["parent_id"]?.stringValue ?? "")
        }
        let sorted = kept.sorted { $0["created_at"]?.stringValue ?? "" > $1["created_at"]?.stringValue ?? "" }.prefix(100)
        return ["comments": .array(sorted.map { comment in
            var made: [String: JSONValue] = [
                "id": comment["id"] ?? .null, "author": comment["user"]?["handle"] ?? .null, "text": comment["message"] ?? .null,
                "createdAt": comment["created_at"] ?? .null,
                "url": .string(FigmaPlace.page(file: place.file, node: comment["client_meta"]?["node_id"]?.stringValue)),
            ]
            if let parent = comment["parent_id"]?.stringValue, !parent.isEmpty { made["reply_to"] = .string(parent) }
            return .object(made)
        })]
    }

    private func files(ofTeam text: String) async throws -> JSONValue {
        // `figma.com/files/team/123/Name`, or `figma.com/files/456/team/123`.
        let parts = text.split(separator: "/").map(String.init)
        let id = parts.firstIndex(of: "team").flatMap { parts.indices.contains($0 + 1) ? parts[$0 + 1] : nil } ?? text
        let team = id.trimmingCharacters(in: .whitespaces).prefix { $0 != "?" }
        guard !team.isEmpty, team.allSatisfy({ $0.isASCII && $0.isNumber }) else { throw Refusal.notATeam }
        let projects = try await get("teams/\(team)/projects")["projects"]?.arrayValue ?? []
        var files: [JSONValue] = []
        for project in projects.prefix(20) {
            guard let id = project["id"]?.stringValue ?? project["id"]?.intValue.map(String.init), id.allSatisfy(\.isNumber) else { continue }
            for file in try await get("projects/\(id)/files")["files"]?.arrayValue ?? [] {
                guard let key = file["key"]?.stringValue else { continue }
                files.append([
                    "name": file["name"] ?? .null, "project": project["name"] ?? .null, "lastModified": file["last_modified"] ?? .null,
                    "url": .string(FigmaPlace.page(file: key)),
                ])
            }
        }
        let sorted = files.sorted { $0["lastModified"]?.stringValue ?? "" > $1["lastModified"]?.stringValue ?? "" }
        var made: [String: JSONValue] = ["files": .array(Array(sorted.prefix(100)))]
        if projects.count > 20 || files.count > 100 { made["note"] = "There are more files than these." }
        return .object(made)
    }

    // MARK: Writing

    private func comment(_ place: FigmaPlace, _ arguments: JSONValue) async throws -> JSONValue {
        guard let message = arguments["message"]?.stringValue, !message.isEmpty else { throw Refusal.noMessage }
        var body: [String: JSONValue] = ["message": .string(message)]
        if let answered = arguments["reply_to"]?.stringValue, !answered.isEmpty {
            body["comment_id"] = .string(answered)
        } else if let node = place.node {
            body["client_meta"] = ["node_id": .string(node), "node_offset": ["x": 0, "y": 0]]
        }
        let made = try await request("files/\(place.file)/comments", body: .object(body))
        return [
            "id": made["id"] ?? .null, "author": made["user"]?["handle"] ?? .null, "text": made["message"] ?? .null,
            "createdAt": made["created_at"] ?? .null, "url": .string(FigmaPlace.page(file: place.file, node: place.node)),
        ]
    }

    // MARK: The API

    enum Refusal: LocalizedError, Equatable {
        case key, permission, notFound, notAFile, notATeam, noNode, noMessage, tooLarge
        case busy(seconds: Int?)
        case other(Int)

        var errorDescription: String? {
            switch self {
            case .key: L("O Figma não aceitou o token.", "Figma did not accept the token.")
            case .permission: L("O token não tem permissão para isto. Crie outro no Figma.", "The token may not do this. Create another in Figma.")
            case .notFound: L("O Figma não achou isto, ou esta conta não tem acesso.", "Figma did not find this, or this account has no access.")
            case .notAFile: L("Falta o link de um arquivo do Figma.", "The link of a Figma file is missing.")
            case .notATeam: L("Falta o link de uma equipe do Figma.", "The link of a Figma team is missing.")
            case .noNode: L("Falta dizer qual quadro: copie o link dele no Figma.", "Which frame is missing: copy its link in Figma.")
            case .noMessage: L("O comentário está vazio.", "The comment is empty.")
            case .tooLarge: L("É grande demais para ler de uma vez.", "It is too large to read at once.")
            case .busy(let seconds?): L("O Figma pediu para esperar \(seconds) s.", "Figma asked to wait \(seconds) s.")
            case .busy: L("O Figma pediu para esperar um pouco.", "Figma asked to wait a little.")
            case .other(let code): L("O Figma deu um erro (código \(code)).", "Figma returned an error (code \(code)).")
            }
        }
    }

    private func get(_ path: String, _ query: [String: String] = [:]) async throws -> JSONValue { try await request(path, query) }

    private func request(_ path: String, _ query: [String: String] = [:], body: JSONValue? = nil) async throws -> JSONValue {
        guard var address = URLComponents(string: "\(Self.address)/\(path)") else { throw Refusal.notFound }
        if !query.isEmpty { address.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = address.url else { throw Refusal.notFound }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.setValue(token, forHTTPHeaderField: "X-Figma-Token")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let data = try await send(request)
        do { return try JSONValue(parsing: data) } catch { throw Refusal.other(200) }
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let session = URLSession(configuration: configuration(), delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch response.statusCode {
        case 200..<300:
            guard data.count <= Self.byteLimit else { throw Refusal.tooLarge }
            return data
        case 401: throw Refusal.key
        case 403:
            let said = (try? JSONValue(parsing: data)).flatMap { ($0["err"] ?? $0["message"])?.stringValue?.lowercased() } ?? ""
            // "Invalid token" and "Token expired" are of the key. "Invalid scope" and "Not allowed" are not.
            throw said.contains("token") && !said.contains("scope") ? Refusal.key : .permission
        case 404: throw Refusal.notFound
        case 400 where (try? JSONValue(parsing: data))?["err"]?.stringValue?.lowercased().contains("large") == true: throw Refusal.tooLarge
        case 429: throw Refusal.busy(seconds: response.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) })
        default: throw Refusal.other(response.statusCode)
        }
    }
}
