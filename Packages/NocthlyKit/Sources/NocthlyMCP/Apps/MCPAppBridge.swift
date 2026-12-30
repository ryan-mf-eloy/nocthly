import Foundation
import NocthlyCore

/// Where an MCP App view is shown, as told to the view.
public struct MCPAppHost: Hashable, Sendable {
    public enum Theme: String, Hashable, Sendable { case light, dark }
    public enum DisplayMode: String, Hashable, Sendable, CaseIterable { case inline, fullscreen, pip }

    public var theme: Theme
    /// CSS variables of the MCP Apps standard, such as `--color-text-primary` and `--font-sans`.
    public var styles: [String: String]
    public var displayMode: DisplayMode
    public var availableDisplayModes: [DisplayMode]
    /// The width the view gets, and how tall it may grow, in points.
    public var width: Double?
    public var maxHeight: Double?
    public var locale: String
    public var timeZone: String
    public var version: String
    /// The tool whose result the view shows.
    public var tool: ToolDescriptor?

    public init(
        theme: Theme, styles: [String: String] = [:], displayMode: DisplayMode = .inline,
        availableDisplayModes: [DisplayMode] = [.inline], width: Double? = nil, maxHeight: Double? = nil,
        locale: String = AppLanguage.current.locale.identifier(.bcp47), timeZone: String = TimeZone.current.identifier,
        version: String = "1.0", tool: ToolDescriptor? = nil
    ) {
        self.theme = theme
        self.styles = styles
        self.displayMode = displayMode
        self.availableDisplayModes = availableDisplayModes
        self.width = width
        self.maxHeight = maxHeight
        self.locale = locale
        self.timeZone = timeZone
        self.version = version
        self.tool = tool
    }

    var context: [String: JSONValue] {
        var context: [String: JSONValue] = [
            "theme": .string(theme.rawValue), "displayMode": .string(displayMode.rawValue),
            "availableDisplayModes": .array(availableDisplayModes.map { .string($0.rawValue) }),
            "locale": .string(locale), "timeZone": .string(timeZone), "platform": "desktop",
            "userAgent": .string("Nocthly/\(version)"), "deviceCapabilities": ["touch": false, "hover": true],
        ]
        if !styles.isEmpty { context["styles"] = ["variables": .object(styles.mapValues(JSONValue.string))] }
        var dimensions: [String: JSONValue] = [:]
        if let width { dimensions["width"] = .double(width) }
        if let maxHeight { dimensions["maxHeight"] = .double(maxHeight) }
        if !dimensions.isEmpty { context["containerDimensions"] = .object(dimensions) }
        if let tool {
            var name = tool.name
            if case .connection(_, let original) = tool.origin { name = original }
            context["toolInfo"] = ["tool": [
                "name": .string(name), "title": .string(tool.title), "description": .string(tool.description),
                "inputSchema": tool.inputSchema,
            ]]
        }
        return context
    }
}

/// The host's side of the conversation with one MCP App view (MCP Apps, 2026-01-26). Knows nothing of WebKit: the
/// owner of the web view passes messages in, and carries out what comes back.
///
/// The view is code from outside. Whatever it asks for that reaches beyond its frame comes out as a request with an
/// id, for the owner to decide and then answer.
public struct MCPAppBridge: Sendable {
    public static let protocolVersion = "2026-01-26"

    public enum Effect: Hashable, Sendable {
        /// Give this message to the view, with `MCPAppPage.deliveryScript(for:)`.
        case send(JSONValue)
        /// Ask the person before opening the link, then call `answerLink`.
        case openLink(URL, request: JSONValue)
        /// Run a tool with `ConnectionManaging.callFromApp`, which asks for approval itself. Then call `answerTool`.
        case callTool(name: String, arguments: JSONValue, request: JSONValue)
        /// The view wants to say this as the person. Ask before sending it, then call `answerMessage`.
        case sendMessage(String, request: JSONValue)
        /// What the model should know about the view from now on. Replaces what the view said before; `nil` clears it.
        /// It is content from outside, like a tool result.
        case updateModelContext(String?)
        /// The size of the view's content, in points.
        case resize(width: Double?, height: Double?)
        case changeDisplayMode(MCPAppHost.DisplayMode)
        case log(level: String, message: String)
        /// The view can be removed.
        case close
    }

    public enum Phase: Hashable, Sendable {
        /// Nothing heard from the view yet.
        case waiting
        /// Introduced, but not ready for data.
        case initializing
        case ready
        /// Told to finish. Remove the view on `.close`, or after a second without it.
        case closing
        case closed
    }

    private enum Pending: Hashable { case link, tool, message }

    private static let pendingLimit = 32
    static let messageLimit = 4 << 20
    static let textLimit = 20_000
    private static let teardownID = JSONValue.string("nocthly-teardown")

    public private(set) var phase = Phase.waiting
    public private(set) var host: MCPAppHost
    private var viewModes: Set<String> = []
    private var pending: [JSONValue: Pending] = [:]
    private var input: JSONValue?
    private var outcome: JSONValue?
    private var hasSentInput = false
    private var hasSentOutcome = false

    /// `input` and `result` are those of the call that brought the view, when they are known already.
    public init(host: MCPAppHost, input: JSONValue? = nil, result: ToolResult? = nil) {
        self.host = host
        self.input = input
        outcome = result.map { Self.notification("ui/notifications/tool-result", Self.encoded($0)) }
    }

    // MARK: From the app

    /// The complete arguments of the call. Sent once.
    public mutating func setInput(_ arguments: JSONValue) -> [Effect] {
        if input == nil { input = arguments }
        return flush()
    }

    /// The result of the call. The view hears of one result, or of the cancellation.
    public mutating func setResult(_ result: ToolResult) -> [Effect] {
        if outcome == nil { outcome = Self.notification("ui/notifications/tool-result", Self.encoded(result)) }
        return flush()
    }

    public mutating func setCancelled(reason: String) -> [Effect] {
        if outcome == nil {
            outcome = Self.notification("ui/notifications/tool-cancelled", ["reason": .string(reason)])
        }
        return flush()
    }

    /// Tells the view what changed in its surroundings, such as dark mode or its width.
    public mutating func update(_ host: MCPAppHost) -> [Effect] {
        let old = self.host.context
        self.host = host
        guard phase == .initializing || phase == .ready else { return [] }
        let changes = host.context.filter { old[$0.key] != $0.value }
        guard !changes.isEmpty else { return [] }
        return [.send(Self.notification("ui/notifications/host-context-changed", .object(changes)))]
    }

    /// Asks the view to finish. Wait for `.close`, but not for long: a stuck view never answers.
    public mutating func close(reason: String = "closed") -> [Effect] {
        switch phase {
        case .waiting:
            phase = .closed
            return [.close]
        case .initializing, .ready:
            phase = .closing
            pending = [:]
            return [.send([
                "jsonrpc": "2.0", "id": Self.teardownID, "method": "ui/resource-teardown",
                "params": ["reason": .string(reason)],
            ])]
        case .closing, .closed:
            return []
        }
    }

    public mutating func answerLink(_ request: JSONValue, isOpened: Bool) -> [Effect] {
        guard take(request, .link) else { return [] }
        return isOpened ? [Self.reply(request, [:])] : [Self.refusal(request, "Link opening denied by user")]
    }

    public mutating func answerMessage(_ request: JSONValue, isSent: Bool) -> [Effect] {
        guard take(request, .message) else { return [] }
        return isSent ? [Self.reply(request, [:])] : [Self.refusal(request, "Message sending denied")]
    }

    public mutating func answerTool(_ request: JSONValue, _ result: Result<ToolResult, any Error>) -> [Effect] {
        guard take(request, .tool) else { return [] }
        switch result {
        case .success(let result): return [Self.reply(request, Self.encoded(result))]
        case .failure(let error): return [Self.refusal(request, error.localizedDescription)]
        }
    }

    // MARK: From the view

    /// A message as the page's script posts it: JSON in a string.
    public mutating func receive(_ text: String) -> [Effect] {
        guard text.utf8.count <= Self.messageLimit, let message = try? JSONValue(parsing: text) else { return [] }
        return receive(message)
    }

    public mutating func receive(_ message: JSONValue) -> [Effect] {
        guard phase != .closed, message["jsonrpc"]?.stringValue == "2.0" else { return [] }
        guard let method = message["method"]?.stringValue else {
            // The only thing this side ever asks for is the teardown. A failed one ends the view too.
            guard phase == .closing, message["id"] == Self.teardownID else { return [] }
            phase = .closed
            return [.close]
        }
        guard phase != .closing else { return [] }
        let params = message["params"] ?? [:]
        guard let id = message["id"], !id.isNull else { return notified(method, params) }
        switch id {
        case .string, .int, .double: return requested(method, params, id)
        default: return []
        }
    }

    private mutating func notified(_ method: String, _ params: JSONValue) -> [Effect] {
        switch method {
        case "ui/notifications/initialized":
            guard phase == .initializing else { return [] }
            phase = .ready
            return flush()
        case "ui/notifications/size-changed":
            let (width, height) = (Self.length(params["width"]), Self.length(params["height"]))
            return phase == .waiting || (width == nil && height == nil) ? [] : [.resize(width: width, height: height)]
        case "ui/notifications/request-teardown":
            return close(reason: "requested by the view")
        case "notifications/message":
            let data = params["data"].map { $0.stringValue ?? $0.jsonString } ?? ""
            return [.log(level: params["level"]?.stringValue ?? "info", message: String(data.prefix(2000)))]
        default:
            return []
        }
    }

    private mutating func requested(_ method: String, _ params: JSONValue, _ id: JSONValue) -> [Effect] {
        switch method {
        case "ping": return [Self.reply(id, [:])]
        case "ui/initialize": return initialize(params, id)
        default: break
        }
        guard phase != .waiting else { return [Self.failure(id, -32600, "ui/initialize must come first")] }
        switch method {
        case "ui/open-link":
            guard let text = params["url"]?.stringValue, let url = Self.link(text) else {
                return [Self.failure(id, -32602, "Invalid URL")]
            }
            return ask(id, .link, .openLink(url, request: id))
        case "tools/call":
            let arguments = params["arguments"] ?? [:]
            guard let name = params["name"]?.stringValue, !name.isEmpty, arguments.objectValue != nil else {
                return [Self.failure(id, -32602, "Invalid tool call")]
            }
            return ask(id, .tool, .callTool(name: name, arguments: arguments, request: id))
        case "ui/message":
            guard params["role"]?.stringValue ?? "user" == "user", let text = Self.text(params["content"]) else {
                return [Self.failure(id, -32602, "Invalid message format")]
            }
            return ask(id, .message, .sendMessage(text, request: id))
        case "ui/update-model-context":
            return [.updateModelContext(Self.modelContext(params)), Self.reply(id, [:])]
        case "ui/request-display-mode":
            return changeDisplayMode(params, id)
        default:
            return [Self.failure(id, -32601, "Method not found: \(method.prefix(80))")]
        }
    }

    private mutating func initialize(_ params: JSONValue, _ id: JSONValue) -> [Effect] {
        guard phase == .waiting else { return [Self.failure(id, -32600, "Already initialized")] }
        phase = .initializing
        viewModes = Set((params["appCapabilities"]?["availableDisplayModes"]?.arrayValue ?? []).compactMap(\.stringValue))
        return [Self.reply(id, [
            "protocolVersion": .string(Self.protocolVersion),
            "hostInfo": ["name": "Nocthly", "version": .string(host.version)],
            "hostCapabilities": [
                "openLinks": [:], "serverTools": [:], "logging": [:], "message": ["text": [:]],
                "updateModelContext": ["text": [:], "structuredContent": [:]],
            ],
            "hostContext": .object(host.context),
        ])]
    }

    private mutating func changeDisplayMode(_ params: JSONValue, _ id: JSONValue) -> [Effect] {
        guard let mode = params["mode"]?.stringValue.flatMap(MCPAppHost.DisplayMode.init) else {
            return [Self.failure(id, -32602, "Unknown display mode")]
        }
        let isAllowed = host.availableDisplayModes.contains(mode)
            && (viewModes.isEmpty || viewModes.contains(mode.rawValue))
        guard isAllowed, mode != host.displayMode else {
            return [Self.reply(id, ["mode": .string(host.displayMode.rawValue)])]
        }
        host.displayMode = mode
        return [.changeDisplayMode(mode), Self.reply(id, ["mode": .string(mode.rawValue)])]
    }

    // MARK: Pieces

    private mutating func ask(_ id: JSONValue, _ kind: Pending, _ effect: Effect) -> [Effect] {
        guard pending[id] == nil else { return [Self.failure(id, -32600, "Request id already in use")] }
        guard pending.count < Self.pendingLimit else { return [Self.refusal(id, "Too many requests")] }
        pending[id] = kind
        return [effect]
    }

    private mutating func take(_ id: JSONValue, _ kind: Pending) -> Bool {
        guard pending[id] == kind else { return false }
        pending[id] = nil
        return true
    }

    /// The view must hear the input before the result, and neither before it is ready.
    private mutating func flush() -> [Effect] {
        guard phase == .ready else { return [] }
        var effects: [Effect] = []
        if !hasSentInput, input != nil || outcome != nil {
            hasSentInput = true
            let arguments = input?.objectValue ?? [:]
            effects.append(.send(Self.notification("ui/notifications/tool-input", ["arguments": .object(arguments)])))
        }
        if !hasSentOutcome, let outcome {
            hasSentOutcome = true
            effects.append(.send(outcome))
        }
        return effects
    }

    private static func notification(_ method: String, _ params: JSONValue) -> JSONValue {
        ["jsonrpc": "2.0", "method": .string(method), "params": params]
    }

    private static func reply(_ id: JSONValue, _ result: JSONValue) -> Effect {
        .send(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private static func failure(_ id: JSONValue, _ code: Int, _ message: String) -> Effect {
        .send(["jsonrpc": "2.0", "id": id, "error": ["code": .int(code), "message": .string(message)]])
    }

    private static func refusal(_ id: JSONValue, _ message: String) -> Effect { failure(id, -32000, message) }

    private static func length(_ value: JSONValue?) -> Double? {
        guard let number = value?.doubleValue, number.isFinite, number > 0 else { return nil }
        return min(number, 10_000)
    }

    private static func link(_ text: String) -> URL? {
        guard text.count <= 4096, let url = URL(string: text), let scheme = url.scheme?.lowercased(),
            ["https", "http"].contains(scheme), url.host?.isEmpty == false, url.user == nil
        else { return nil }
        return url
    }

    /// The text of one content block or of several. Anything else in a message is refused.
    private static func text(_ content: JSONValue?) -> String? {
        let blocks = content?.arrayValue ?? content.map { [$0] } ?? []
        let texts = blocks.map { $0["type"]?.stringValue == "text" ? $0["text"]?.stringValue : nil }
        let text = texts.compactMap { $0 }.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, texts.allSatisfy({ $0 != nil }), text.count <= textLimit else { return nil }
        return text
    }

    private static func modelContext(_ params: JSONValue) -> String? {
        var parts = (params["content"]?.arrayValue ?? []).compactMap { $0["text"]?.stringValue }
        if let data = params["structuredContent"], data.objectValue?.isEmpty == false { parts.append(data.jsonString) }
        let text = parts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.prefix(textLimit))
    }

    /// A result the way MCP writes it.
    static func encoded(_ result: ToolResult) -> JSONValue {
        var object: [String: JSONValue] = [
            "content": .array(result.content.map { part in
                switch part {
                case .text(let text): ["type": "text", "text": .string(text)]
                case .image(let image):
                    ["type": "image", "data": .string(image.data.base64EncodedString()), "mimeType": .string(image.mimeType)]
                case .link(let url, let title):
                    ["type": "resource_link", "uri": .string(url), "name": .string(title ?? url)]
                }
            }),
            "isError": .bool(result.isError),
        ]
        if let structured = result.structured, structured.objectValue != nil { object["structuredContent"] = structured }
        if let meta = result.meta, meta.objectValue != nil { object["_meta"] = meta }
        return .object(object)
    }
}
