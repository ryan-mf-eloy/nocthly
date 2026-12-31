import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMCP

@Suite struct AppBridgeTests {
    private let host = MCPAppHost(theme: .dark, styles: ["--font-sans": "system-ui"], availableDisplayModes: [.inline, .fullscreen], width: 400, maxHeight: 300, locale: "pt-BR", timeZone: "America/Sao_Paulo")

    private func request(_ method: String, _ params: JSONValue = [:], id: JSONValue = 1) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "method": .string(method), "params": params]
    }
    private func notice(_ method: String, _ params: JSONValue = [:]) -> JSONValue {
        ["jsonrpc": "2.0", "method": .string(method), "params": params]
    }
    private func sent(_ effects: [MCPAppBridge.Effect]) -> [JSONValue] {
        effects.compactMap { if case .send(let message) = $0 { message } else { nil } }
    }
    private func code(_ effects: [MCPAppBridge.Effect]) -> Int? { sent(effects).first?["error"]?["code"]?.intValue }

    private func ready(modes: JSONValue = ["inline", "fullscreen"]) -> MCPAppBridge {
        var bridge = MCPAppBridge(host: host)
        _ = bridge.receive(request("ui/initialize", ["appCapabilities": ["availableDisplayModes": modes]]))
        _ = bridge.receive(notice("ui/notifications/initialized"))
        return bridge
    }

    @Test func handshakeComesBeforeData() throws {
        let result = ToolResult(callID: "1", content: [.text("hi")], structured: ["a": 1], meta: ["k": "v"])
        var bridge = MCPAppBridge(host: host, input: ["q": "x"])
        #expect(bridge.setResult(result).isEmpty)
        #expect(code(bridge.receive(request("tools/call", ["name": "x"]))) == -32600)
        #expect(sent(bridge.receive(request("ping", id: "p")))[0] == ["jsonrpc": "2.0", "id": "p", "result": [:]])

        let answer = sent(bridge.receive(request("ui/initialize", ["protocolVersion": "2026-01-26", "appInfo": ["name": "v"]])))[0]
        #expect(answer["id"] == 1)
        #expect(answer["result"]?["protocolVersion"] == "2026-01-26")
        let context = answer["result"]?["hostContext"]
        #expect(context?["theme"] == "dark" && context?["locale"] == "pt-BR" && context?["displayMode"] == "inline")
        #expect(context?["styles"]?["variables"]?["--font-sans"] == "system-ui")
        #expect(context?["containerDimensions"]?["width"]?.doubleValue == 400)
        #expect(answer["result"]?["hostCapabilities"]?["serverTools"] != nil)
        #expect(answer["result"]?["hostCapabilities"]?["serverResources"] == nil)
        #expect(code(bridge.receive(request("ui/initialize"))) == -32600)

        let data = sent(bridge.receive(notice("ui/notifications/initialized")))
        #expect(data.map { $0["method"] } == ["ui/notifications/tool-input", "ui/notifications/tool-result"])
        #expect(data[0]["params"] == ["arguments": ["q": "x"]])
        #expect(data[1]["params"]?["structuredContent"] == ["a": 1] && data[1]["params"]?["_meta"] == ["k": "v"])
        #expect(data[1]["params"]?["content"] == [["type": "text", "text": "hi"]])
        // Each is said once.
        #expect(bridge.receive(notice("ui/notifications/initialized")).isEmpty)
        #expect(bridge.setResult(result).isEmpty && bridge.setInput([:]).isEmpty)
    }

    @Test func dataThatArrivesLater() {
        var bridge = ready()
        #expect(sent(bridge.setInput(["q": 1])).map { $0["method"] } == ["ui/notifications/tool-input"])
        #expect(sent(bridge.setCancelled(reason: "stop")).map { $0["method"] } == ["ui/notifications/tool-cancelled"])
        #expect(bridge.setResult(.text("late", callID: "1")).isEmpty)

        var other = ready()
        #expect(sent(other.setResult(.text("x", callID: "1"))).map { $0["method"] } == ["ui/notifications/tool-input", "ui/notifications/tool-result"])
    }

    @Test func linksAreAskedFirst() {
        var bridge = ready()
        let url = URL(string: "https://a.test/x")!
        #expect(bridge.receive(request("ui/open-link", ["url": "https://a.test/x"], id: 5)) == [.openLink(url, request: 5)])
        #expect(code(bridge.receive(request("ui/open-link", ["url": "https://a.test/x"], id: 5))) == -32600)
        #expect(code(bridge.answerLink(5, isOpened: false)) == -32000)
        #expect(bridge.answerLink(5, isOpened: true).isEmpty)
        _ = bridge.receive(request("ui/open-link", ["url": "https://a.test/x"], id: 6))
        #expect(sent(bridge.answerLink(6, isOpened: true))[0]["result"] == [:])
        for bad in ["javascript:alert(1)", "file:///etc/passwd", "https://", "x", "https://u:p@a.test"] {
            #expect(code(bridge.receive(request("ui/open-link", ["url": .string(bad)]))) == -32602, "\(bad)")
        }
    }

    @Test func toolCallsGoOutAndComeBack() {
        var bridge = ready()
        #expect(bridge.receive(request("tools/call", ["name": "refresh", "arguments": ["a": 1]], id: "t"))
            == [.callTool(name: "refresh", arguments: ["a": 1], request: "t")])
        // Only the right kind of answer closes a request.
        #expect(bridge.answerLink("t", isOpened: true).isEmpty)
        let answer = sent(bridge.answerTool("t", .success(.text("ok", callID: "c"))))[0]
        #expect(answer["result"]?["content"]?[0]?["text"] == "ok" && answer["result"]?["isError"] == false)
        _ = bridge.receive(request("tools/call", ["name": "refresh"], id: "u"))
        #expect(code(bridge.answerTool("u", .failure(ConnectionError.toolBlocked("refresh")))) == -32000)
        #expect(code(bridge.receive(request("tools/call", ["arguments": [:]]))) == -32602)
        #expect(code(bridge.receive(request("tools/call", ["name": "x", "arguments": [1]]))) == -32602)
        for index in 0..<32 { _ = bridge.receive(request("tools/call", ["name": "x"], id: .int(100 + index))) }
        #expect(code(bridge.receive(request("tools/call", ["name": "x"], id: 999))) == -32000)
    }

    @Test func messagesAndContext() {
        var bridge = ready()
        let text: JSONValue = ["type": "text", "text": " hello "]
        #expect(bridge.receive(request("ui/message", ["role": "user", "content": text], id: 2)) == [.sendMessage("hello", request: 2)])
        #expect(sent(bridge.answerMessage(2, isSent: true))[0]["result"] == [:])
        #expect(bridge.receive(request("ui/message", ["role": "user", "content": [text, text]], id: 3)) == [.sendMessage("hello \n\n hello", request: 3)])
        #expect(code(bridge.receive(request("ui/message", ["role": "system", "content": text]))) == -32602)
        #expect(code(bridge.receive(request("ui/message", ["role": "user", "content": ["type": "image", "data": ""]]))) == -32602)

        let update = bridge.receive(request("ui/update-model-context", ["content": [text], "structuredContent": ["n": 1]], id: 4))
        #expect(update.first == .updateModelContext("hello \n\n{\"n\":1}"))
        #expect(sent(update)[0]["result"] == [:])
        #expect(bridge.receive(request("ui/update-model-context", [:])).first == .updateModelContext(nil))
    }

    @Test func displayModes() {
        var bridge = ready()
        let change = bridge.receive(request("ui/request-display-mode", ["mode": "fullscreen"]))
        #expect(change.first == .changeDisplayMode(.fullscreen) && sent(change)[0]["result"] == ["mode": "fullscreen"])
        // The host has no picture in picture, and answers with where the view is.
        #expect(bridge.receive(request("ui/request-display-mode", ["mode": "pip"])).count == 1)
        #expect(sent(bridge.receive(request("ui/request-display-mode", ["mode": "pip"])))[0]["result"] == ["mode": "fullscreen"])
        #expect(code(bridge.receive(request("ui/request-display-mode", ["mode": "huge"]))) == -32602)
        var narrow = ready(modes: ["inline"])
        #expect(sent(narrow.receive(request("ui/request-display-mode", ["mode": "fullscreen"])))[0]["result"] == ["mode": "inline"])

        var light = bridge.host
        light.theme = .light
        #expect(sent(bridge.update(light))[0] == ["jsonrpc": "2.0", "method": "ui/notifications/host-context-changed", "params": ["theme": "light"]])
        #expect(bridge.update(light).isEmpty)
    }

    @Test func noticesAndNoise() {
        var bridge = ready()
        #expect(bridge.receive(notice("ui/notifications/size-changed", ["width": 100, "height": 1e9])) == [.resize(width: 100, height: 10_000)])
        #expect(bridge.receive(notice("ui/notifications/size-changed", ["height": -4])).isEmpty)
        #expect(bridge.receive(notice("notifications/message", ["level": "error", "data": ["a": 1]])) == [.log(level: "error", message: "{\"a\":1}")])
        #expect(code(bridge.receive(request("resources/read"))) == -32601)
        #expect(code(bridge.receive(request("sampling/createMessage"))) == -32601)
        #expect(bridge.receive(notice("anything")).isEmpty)
        #expect(bridge.receive("not json").isEmpty && bridge.receive("[]").isEmpty && bridge.receive(["id": 1, "method": "ping"]).isEmpty)
        #expect(bridge.receive(request("ping", id: ["x": 1])).isEmpty)
        #expect(bridge.receive(String(repeating: " ", count: MCPAppBridge.messageLimit + 1)).isEmpty)
    }

    @Test func teardown() {
        var fresh = MCPAppBridge(host: host)
        #expect(fresh.close() == [.close] && fresh.phase == .closed)

        var bridge = ready()
        _ = bridge.receive(request("tools/call", ["name": "x"], id: 7))
        let asked = sent(bridge.close(reason: "done"))[0]
        #expect(asked["method"] == "ui/resource-teardown" && asked["params"] == ["reason": "done"])
        #expect(bridge.close().isEmpty && bridge.answerTool(7, .success(.text("", callID: ""))).isEmpty)
        #expect(bridge.receive(request("tools/call", ["name": "x"])).isEmpty)
        #expect(bridge.receive(["jsonrpc": "2.0", "id": "other", "result": [:]]).isEmpty)
        #expect(bridge.receive(["jsonrpc": "2.0", "id": asked["id"]!, "result": [:]]) == [.close])
        #expect(bridge.phase == .closed)

        var leaving = ready()
        #expect(sent(leaving.receive(notice("ui/notifications/request-teardown"))).count == 1)
    }
}

@Suite struct AppPageTests {
    @Test func withoutDomainsThereIsNoNetwork() {
        let policy = MCPAppPage.contentSecurityPolicy(for: AppResource(html: ""))
        #expect(policy.contains("default-src 'none'") && policy.contains("connect-src 'none'"))
        #expect(policy.contains("frame-src 'none'") && !policy.contains("http"))
    }

    @Test func onlyDeclaredOriginsPass() {
        let policy = MCPAppPage.contentSecurityPolicy(for: AppResource(
            html: "", connectDomains: ["https://api.a.test/v1", "wss://ws.a.test:8080", "api.b.test"],
            resourceDomains: ["https://*.cdn.test", "wss://no.test"]
        ))
        #expect(policy.contains("connect-src https://api.a.test wss://ws.a.test:8080 https://api.b.test;"))
        #expect(policy.contains("script-src 'self' 'unsafe-inline' https://*.cdn.test;"))
        #expect(!policy.contains("no.test"))
        let bad = ["*", "https://*", "https://*.com", "http://a.test", "data:", "'unsafe-eval'", "https://a.test; script-src *", "https://a.test\"><script>", "https:", "https://a b.test", "javascript://a.test"]
        #expect(MCPAppPage.origins(bad, schemes: ["https", "wss"]).isEmpty)
    }

    @Test func thePageCarriesItsPolicy() {
        let html = MCPAppPage.html(for: AppResource(html: "<!DOCTYPE html><html><head></head></html>"))
        #expect(html.hasPrefix("<!DOCTYPE html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'"))
        #expect(html.hasSuffix("<html><head></head></html>"))
    }

    @Test func messagesCannotEscapeTheirString() throws {
        let text = "\"\\</script><!-- \u{2028}\n é 😀"
        let script = MCPAppPage.deliveryScript(for: ["t": .string(text)])
        #expect(script.allSatisfy { $0.isASCII && !$0.isNewline })
        let literal = try #require(script.firstMatch(of: /\((".*")\);$/)?.1)
        #expect(!literal.contains("<") && !literal.dropFirst().dropLast().contains("\""))
        // A JavaScript string of this form is a JSON string too.
        let message = try JSONDecoder().decode(String.self, from: Data(literal.utf8))
        #expect(try JSONValue(parsing: message) == ["t": .string(text)])
    }
}
