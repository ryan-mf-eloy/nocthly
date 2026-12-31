import Foundation
import MCP
import NocthlyCore
import Testing
@testable import NocthlyMCP

@Suite struct RefusalReaderTests {
    private let call = #"{"jsonrpc":"2.0","id":"7","method":"tools/call","params":{"name":"create_event"}}"#

    private func meant(_ body: String, to request: String? = nil, status: Int, challenge: String? = nil, hasSession: Bool = false) -> JSONValue? {
        RefusalReader.meant(by: Data(body.utf8), to: Data((request ?? call).utf8), status: status, challenge: challenge, hasSession: hasSession)
            .flatMap { try? JSONValue(parsing: String(decoding: $0, as: UTF8.self)) }
    }

    /// The shape Google answers with, as recorded from its calendar server.
    private func google(_ text: String) -> String {
        #"{"id":"7","jsonrpc":"2.0","result":{"content":[{"text":"\#(text)","type":"text"}],"isError":true}}"#
    }

    @Test(arguments: [400, 403, 404, 409, 412, 429, 500, 503])
    func whatAToolSaysIsKeptWhateverTheNumber(_ status: Int) throws {
        let body = google("Calendar not found.")
        #expect(meant(body, status: status) == (try JSONValue(parsing: body)))
    }

    @Test func aRefusalInAnotherShapeBecomesTheAnswerOfTheTool() {
        for body in [
            #"{"error":{"code":400,"message":"Invalid start time.","status":"INVALID_ARGUMENT"}}"#, #"{"message":"Invalid start time."}"#,
            #"{"detail":"Invalid start time."}"#, #"{"error":"Invalid start time."}"#, "Invalid\n start time.",
        ] {
            let answer = meant(body, status: 400)
            #expect(answer?["id"] == "7" && answer?["result"]?["isError"] == true)
            #expect(answer?["result"]?["content"]?.arrayValue?.first?["text"] == "Invalid start time. (HTTP 400)")
        }
    }

    @Test func signingInAndSessionsStayWithTheTransport() {
        #expect(!RefusalReader.reads("POST", status: 401) && !RefusalReader.reads("GET", status: 404) && !RefusalReader.reads("POST", status: 200))
        #expect(meant(google("no"), status: 401) == nil)
        #expect(meant(#"{"error":"insufficient_scope"}"#, status: 403, challenge: #"Bearer error="insufficient_scope", scope="a""#) == nil)
        #expect(meant(#"{"error":"Session not found"}"#, status: 404, hasSession: true) == nil)
        #expect(meant(#"{"jsonrpc":"2.0","id":"7","error":{"code":-32001,"message":"Session not found"}}"#, status: 404, hasSession: true) == nil)
        #expect(meant(google("Event not found."), status: 404, hasSession: true) != nil)
    }

    /// Whether there is a server at all is told by the number, and one that is down is worth another try.
    @Test func whileConnectingOnlyANoHasAReason() {
        let list = #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#
        #expect(meant("Not Found", to: list, status: 404) == nil && meant(#"{"message":"Down"}"#, to: list, status: 503) == nil)
        let no = meant(#"{"error":{"message":"Calendar MCP API has not been used in project 1 before or it is disabled."}}"#, to: list, status: 403)
        #expect(no?["id"] == 1 && no?["error"]?["message"]?.stringValue?.hasPrefix("Calendar MCP API") == true)
        #expect(meant("<html>Forbidden</html>", to: list, status: 403) == nil && meant("", status: 500) == nil)
        #expect(meant("Nope", to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#, status: 403) == nil)
    }

    @Test func aReasonHoldsNoKey() {
        #expect(RefusalReader.tidy("Token ya29.a0AfH6SMBx1234567890 is wrong\n") == "Token … is wrong")
        #expect(RefusalReader.tidy("Header: Bearer abcdefghijklmnop.") == "Header: Bearer …")
        #expect(RefusalReader.tidy(" ") == nil && RefusalReader.tidy(String(repeating: "a ", count: 900))?.count == 601)
    }
}

@Suite struct FailureWordsTests {
    private func words(_ error: any Error, _ moment: ConnectionFailure.Moment) -> String { ConnectionFailure(error).message(auth: .none, during: moment) }

    /// An event that is gone used to read as an address with no MCP server.
    @Test func aNumberMeansSomethingElseInACall() {
        for status in [400, 403, 404] {
            let error = MCPError.transportError(HTTPStatusError(statusCode: status))
            #expect(words(error, .calling) != words(error, .connecting) && !words(error, .calling).contains("MCP"))
        }
        for error in [MCPError.methodNotFound(nil), .parseError(nil), .internalError(nil), .requestFinished] {
            #expect(!words(error, .calling).contains("MCP"))
        }
        #expect(words(MCPError.transportError(HTTPStatusError(statusCode: 404)), .connecting).contains("MCP"))
    }

    /// Repeating something that only seemed to fail would send it twice.
    @Test func aLostAnswerIsNotARefusal() {
        for error in [URLError(.timedOut), URLError(.networkConnectionLost), HTTPStatusError(statusCode: 504), MCPError.connectionClosed] as [any Error] {
            #expect(ConnectionFailure(error).mayHaveArrived)
        }
        for error in [URLError(.notConnectedToInternet), HTTPStatusError(statusCode: 403), MCPError.invalidParams(nil), ConnectionError.toolUnavailable("x")] as [any Error] {
            #expect(!ConnectionFailure(error).mayHaveArrived)
        }
    }

    @Test func theReasonOfTheServerIsShown() {
        #expect(words(MCPError.serverError(code: .init(rawValue: -32_050), message: "Only for paid plans."), .connecting).contains("Only for paid plans."))
        let off = "Calendar API has not been used in project 1 before or it is disabled. Enable it by visiting https://console.developers.google.com/apis/api/calendar-json.googleapis.com/overview?project=1 then retry."
        let text = words(MCPError.serverError(code: .init(rawValue: -32_050), message: off), .connecting)
        #expect(text.hasSuffix("https://console.developers.google.com/apis/api/calendar-json.googleapis.com/overview?project=1") && !text.contains("has not been used"))
    }
}

@Suite struct SchemaReaderTests {
    @Test func aShapeIsWrittenWhereItIsUsed() throws {
        let schema = try JSONValue(parsing: fixture("google-create-event.json"))
        let read = SchemaReader.standalone(schema)
        #expect(!read.jsonString.contains("$ref") && !read.jsonString.contains("$defs") && !read.jsonString.contains("x-google"))
        let people = read["properties"]?["attendees"]
        #expect(people?["type"] == "array" && people?["items"]?["required"] == ["email"])
        #expect(people?["items"]?["properties"]?["email"]?["type"] == "string")
        // Only an answer has them, or they are the old way.
        #expect(people?["items"]?["properties"]?["self"] == nil && read["properties"]?["attendeeEmails"] == nil)
        #expect(read["properties"]?["guestPermissions"]?["description"] == "Optional. Guest permissions.")
        #expect(read["required"] == ["summary", "startTime", "endTime"])
    }

    @Test func aShapeInsideItselfEnds() {
        let tree: JSONValue = [
            "type": "object", "properties": ["root": ["$ref": "#/$defs/Node"], "away": ["$ref": "https://x.test/a.json"], "x-id": ["type": "string"]],
            "$defs": ["Node": ["type": "object", "properties": ["children": ["type": "array", "items": ["$ref": "#/$defs/Node"]]]]],
        ]
        let read = SchemaReader.standalone(tree)
        #expect(read["properties"]?["root"]?["properties"]?["children"]?["items"] == ["type": "object"])
        #expect(read["properties"]?["away"] == ["type": "object"] && read["properties"]?["x-id"] == ["type": "string"])
        #expect(SchemaReader.standalone("odd") == "odd" && SchemaReader.standalone(["type": "object"]) == ["type": "object"])
    }

    @Test func oneThatMultipliesStaysAsItCame() {
        var shapes: [String: JSONValue] = ["S0": ["type": "string"]]
        for level in 1...9 { shapes["S\(level)"] = ["type": "object", "properties": .object(Dictionary(uniqueKeysWithValues: (0..<6).map { ("p\($0)", ["$ref": .string("#/$defs/S\(level - 1)")]) }))] }
        let schema: JSONValue = ["type": "object", "properties": ["a": ["$ref": "#/$defs/S9"]], "$defs": .object(shapes)]
        #expect(SchemaReader.standalone(schema) == schema)
    }
}
