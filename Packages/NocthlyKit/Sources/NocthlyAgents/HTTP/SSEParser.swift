import Foundation

public struct ServerSentEvent: Hashable, Sendable {
    /// Empty when the server did not name the event.
    public var event: String
    public var data: String

    public init(event: String = "", data: String) {
        self.event = event
        self.data = data
    }
}

/// Incremental parser for `text/event-stream`. Chunks may be split anywhere, even inside a character or a CRLF.
public struct SSEParser: Sendable {
    private var line: [UInt8] = []
    private var lastWasCarriageReturn = false
    private var isFirstLine = true
    private var event = ""
    private var data: [String] = []

    public init() {}

    public mutating func feed(_ chunk: Data) -> [ServerSentEvent] {
        var events: [ServerSentEvent] = []
        for byte in chunk {
            switch byte {
            case UInt8(ascii: "\n"):
                if !lastWasCarriageReturn { endLine(into: &events) }
                lastWasCarriageReturn = false
            case UInt8(ascii: "\r"):
                endLine(into: &events)
                lastWasCarriageReturn = true
            default:
                line.append(byte)
                lastWasCarriageReturn = false
            }
        }
        return events
    }

    /// Call when the stream ends. Returns the last event when the server left out its closing blank line.
    public mutating func finish() -> ServerSentEvent? {
        var events: [ServerSentEvent] = []
        if !line.isEmpty { endLine(into: &events) }
        dispatch(into: &events)
        return events.first
    }

    private mutating func endLine(into events: inout [ServerSentEvent]) {
        defer { line.removeAll(keepingCapacity: true) }
        if isFirstLine {
            isFirstLine = false
            if line.starts(with: [0xEF, 0xBB, 0xBF]) { line.removeFirst(3) }
        }
        guard !line.isEmpty else { return dispatch(into: &events) }
        let colon = line.firstIndex(of: UInt8(ascii: ":")) ?? line.endIndex
        guard colon != line.startIndex else { return } // Comment, used as keep-alive.
        var value = line[min(colon + 1, line.endIndex)...]
        if value.first == UInt8(ascii: " ") { value = value.dropFirst() }
        switch String(decoding: line[..<colon], as: UTF8.self) {
        case "event": event = String(decoding: value, as: UTF8.self)
        case "data": data.append(String(decoding: value, as: UTF8.self))
        default: break
        }
    }

    private mutating func dispatch(into events: inout [ServerSentEvent]) {
        if !data.isEmpty { events.append(ServerSentEvent(event: event, data: data.joined(separator: "\n"))) }
        event = ""
        data.removeAll()
    }
}
