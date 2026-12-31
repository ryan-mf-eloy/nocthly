import Foundation
import NocthlyCore

/// Keeps what a server says when it refuses a request.
///
/// A tool that fails can answer with an HTTP error and the reason in its body. Google does it for everything: a calendar
/// that is not there is a 404, a wrong date is a 400, and an API that is off is a 403. The MCP transport reads such a body
/// only when it is a JSON-RPC error, and otherwise all that is left of it is the number, which then reads as an address
/// where there is no MCP server at all.
enum RefusalReader {
    static let limit = 1 << 20

    /// Whether the body of a reply is worth waiting for. Signing in again answers a 401.
    static func reads(_ method: String?, status: Int) -> Bool { method == "POST" && status >= 400 && status != 401 }

    /// The reply that the server meant, to deliver with a 200. `nil` leaves it as it came.
    /// - Parameters:
    ///   - request: the message that was sent.
    ///   - hasSession: a 404 then says that the session ended.
    static func meant(by body: Data, to request: Data, status: Int, challenge: String?, hasSession: Bool) -> Data? {
        guard reads("POST", status: status), !(status == 403 && challenge?.contains("insufficient_scope") == true),
              let message = try? JSONValue(parsing: String(decoding: request, as: UTF8.self)), let id = message["id"], !id.isNull,
              let method = message["method"]?.stringValue
        else { return nil }
        let isCall = method == "tools/call", hasEnded = status == 404 && hasSession
        let answer = try? JSONValue(parsing: String(decoding: body, as: UTF8.self))
        if let answer, answer["id"] == id {
            if answer["result"]?.objectValue != nil { return body }
            if answer["error"]?.objectValue != nil, isCall, !hasEnded { return body }
        }
        guard !hasEnded, let reason = reason(in: answer, or: body) else { return nil }
        if isCall {
            // Not the number alone: whoever called has to know what to change.
            let result: JSONValue = ["content": [["type": "text", "text": .string("\(reason) (HTTP \(status))")]], "isError": true]
            return Data(JSONValue.object(["jsonrpc": "2.0", "id": id, "result": result]).jsonString.utf8)
        }
        // The others say enough with their number, and some of them are worth another try.
        guard status == 403 else { return nil }
        return Data(JSONValue.object(["jsonrpc": "2.0", "id": id, "error": ["code": .int(refused), "message": .string(reason)]]).jsonString.utf8)
    }

    /// The code of an error made here.
    static let refused = -32_050

    private static func reason(in answer: JSONValue?, or body: Data) -> String? {
        if let answer {
            let error = answer["error"]
            let texts = [
                error?["message"], answer["error_description"], answer["message"], answer["detail"], error, answer["title"],
                answer["errors"]?.arrayValue?.first?["message"], answer["errors"]?.arrayValue?.first,
            ]
            return texts.lazy.compactMap { $0?.stringValue }.compactMap(tidy).first
        }
        // A page is made for a browser.
        let text = String(decoding: body.prefix(2000), as: UTF8.self)
        return text.contains("<") ? nil : tidy(text)
    }

    /// One short line, without anything that looks like a key.
    static func tidy(_ text: String) -> String? {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacing(/(?i)bearer\s+[\w.~+\/=-]{8,}/, with: "Bearer …")
            .replacing(/\b(ya29\.|gh[a-z]_|github_pat_|glpat-|sk-|xox[a-z]-|phx_|eyJ)[\w.\/=-]{8,}/, with: "…")
        guard line.count > 2 else { return nil }
        return line.count > 600 ? line.prefix(600) + "…" : line
    }
}
