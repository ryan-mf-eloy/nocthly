import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMCP

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@Suite(.serialized) struct FigmaTests {
    private func with(
        _ answer: @escaping @Sendable (StubRequest) -> StubResponse, _ body: (FigmaServer) async throws -> Void
    ) async throws {
        let hosts = ["api.figma.com", "figma-pictures.test"]
        StubProtocol.services.withLock { services in for host in hosts { services[host] = answer } }
        defer { StubProtocol.services.withLock { services in for host in hosts { services[host] = nil } } }
        try await body(FigmaServer(token: "figd_secret") {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [StubProtocol.self]
            return configuration
        })
    }

    private func call(_ name: String, _ arguments: JSONValue) -> ToolCall { ToolCall(id: "1", name: name, arguments: arguments) }

    @Test func readsTheAddressesOfFigma() {
        #expect(FigmaPlace("https://www.figma.com/design/AbC123/Painel?node-id=12-34&t=x") == FigmaPlace("AbC123", node: "12:34"))
        #expect(FigmaPlace("https://figma.com/file/AbC123/Painel/")?.node == nil)
        #expect(FigmaPlace("https://www.figma.com/design/AbC123/branch/Def456/Painel")?.file == "Def456")
        for text in ["https://evil.test/design/AbC123/x", "https://figma.com.evil.test/file/AbC123", "../me", "", "https://www.figma.com/community/plugin/1"] {
            #expect(FigmaPlace(text) == nil, "\(text)")
        }
    }

    @Test func aFileIsItsPagesAndFrames() async throws {
        try await with({ request in
            request.headers["X-Figma-Token"] == "figd_secret" && request.url.path == "/v1/files/AbC" ? .json([
                "name": "Painel", "lastModified": "2026-03-01T10:00:00Z", "document": ["children": [
                    ["id": "0:1", "name": "Início", "children": [["id": "1:2", "name": "Entrar", "type": "FRAME"], ["id": "1:3", "name": "Velho", "type": "FRAME", "visible": false]]],
                ]],
            ]) : .status(403)
        }) { server in
            let result = try await server.call(call("get_file", ["file": "https://www.figma.com/design/AbC/x"]))
            let frames = result.structured?["pages"]?[0]?["frames"]?.arrayValue
            #expect(frames?.compactMap { $0["name"]?.stringValue } == ["Entrar"])
            #expect(frames?.first?["url"]?.stringValue == "https://www.figma.com/design/AbC?node-id=1-2")
        }
    }

    @Test func aDesignSaysWhatMatters() async throws {
        try await with({ _ in
            .json(["name": "Painel", "nodes": ["1:2": ["document": [
                "id": "1:2", "name": "Botão", "type": "FRAME", "absoluteBoundingBox": ["x": 0, "y": 0, "width": 120.04, "height": 32],
                "layoutMode": "HORIZONTAL", "itemSpacing": 8, "paddingLeft": 12, "paddingRight": 12, "cornerRadius": 6,
                "fills": [["type": "SOLID", "opacity": 0.5, "color": ["r": 1, "g": 0, "b": 0, "a": 1]]],
                "children": [["id": "1:3", "name": "Texto", "type": "TEXT", "characters": "Salvar", "style": ["fontFamily": "Inter", "fontWeight": 600, "fontSize": 13, "lineHeightPx": 18.2]]],
            ]]]])
        }) { server in
            let result = try await server.call(call("get_node", ["file": "AbC", "node": "1-2"]))
            let design = result.structured?["design"]
            #expect(design?["size"]?.stringValue == "120×32" && design?["fill"]?.stringValue == "#FF0000 50%" && design?["radius"]?.stringValue == "6")
            #expect(design?["layout"]?.stringValue == "horizontal, gap 8, padding 0 12 0 12")
            #expect(design?["children"]?[0]?["font"]?.stringValue == "Inter 600 13/18.2")
            #expect(design?["children"]?[0]?["text"]?.stringValue == "Salvar")
        }
    }

    /// The key is for Figma and not for whoever keeps its pictures.
    @Test func aPictureIsFetchedWithoutTheKey() async throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let keys = MutexBox<[String: String?]>([:])
        try await with({ request in
            keys.withLock { $0[request.url.host ?? ""] = request.headers["X-Figma-Token"] }
            return request.url.host == "api.figma.com"
                ? .json(["err": nil, "images": ["1:2": "https://figma-pictures.test/a.png"]]) : StubResponse(status: 200, headers: [:], body: png)
        }) { server in
            let result = try await server.call(call("get_image", ["file": "AbC", "node": "1:2"]))
            #expect(result.content.first == .image(ImageAttachment(data: png, mimeType: "image/png")))
        }
        #expect(keys.withLock { $0 } == ["api.figma.com": "figd_secret", "figma-pictures.test": nil])
    }

    @Test func commentsLeaveOutWhatIsResolved() async throws {
        try await with({ request in
            if request.method == "POST" { return .json(["id": "9", "message": "Certo", "user": ["handle": "Ana"], "created_at": "2026-03-02T10:00:00Z"]) }
            return .json(["comments": [
                ["id": "1", "message": "Falta contraste", "user": ["handle": "Bia"], "created_at": "2026-03-01T10:00:00Z", "client_meta": ["node_id": "1:2"]],
                ["id": "2", "message": "Feito", "user": ["handle": "Ana"], "created_at": "2026-03-01T09:00:00Z", "resolved_at": "2026-03-01T11:00:00Z"],
                ["id": "3", "message": "Obrigada", "parent_id": "2", "user": ["handle": "Bia"], "created_at": "2026-03-01T10:30:00Z"],
            ]])
        }) { server in
            let open = try await server.call(call("list_comments", ["file": "AbC"])).structured?["comments"]?.arrayValue
            #expect(open?.compactMap { $0["id"]?.stringValue } == ["1"] && open?.first?["author"]?.stringValue == "Bia")
            let all = try await server.call(call("list_comments", ["file": "AbC", "include_resolved": true])).structured?["comments"]?.arrayValue
            #expect(all?.count == 3)
            #expect(try await server.call(call("add_comment", ["file": "AbC", "message": "Certo", "reply_to": "1"])).structured?["id"]?.stringValue == "9")
        }
    }

    @Test func tellsAKeyFromAPermission() async throws {
        try await with({ request in
            .json(["err": .string(request.url.path.hasSuffix("/me") ? "Invalid token" : "Invalid scope(s): file_comments:read. This token…")], status: 403)
        }) { server in
            await #expect(throws: FigmaServer.Refusal.key) { _ = try await server.call(call("whoami", [:])) }
            await #expect(throws: FigmaServer.Refusal.permission) { _ = try await server.call(call("list_comments", ["file": "AbC"])) }
            await #expect(throws: ConnectionError.signInRefused(nil)) { try await server.link().prepare() }
        }
    }

    @Test func connectsLikeAnyOtherServer() async throws {
        try await with({ _ in .json(["handle": "Ana", "email": "ana@exemplo.com"]) }) { _ in
            let harness = Harness([], opener: .live(protocolClasses: { [StubProtocol.self] }))
            let made = try ConnectionCatalog.figma.newConnection([.token: "figd_secret"])
            try await harness.manager.save(made.config, secret: made.secret)
            for _ in 0..<300 {
                if case .connected = await harness.manager.currentStates().first?.status { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            let state = try #require(await harness.manager.currentStates().first)
            #expect(state.status == .connected(toolCount: FigmaServer.tools.count), "\(state.status)")
            #expect(state.config.account == "ana@exemplo.com")
            let tools = await harness.manager.tools()
            #expect(tools.filter { $0.access != .read }.map(\.name) == ["figma_add_comment"])
            let result = try await harness.manager.call(ToolCall(id: "1", name: "figma_whoami", arguments: [:]))
            #expect(!result.isError)
            try await harness.manager.remove(id: made.config.id)
        }
    }
}
