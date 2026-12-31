import Foundation

/// Cuts a stream of bytes into lines. A line with a cover in it has hundreds of thousands of bytes and comes in many pieces.
struct LineSplitter: Sendable {
    /// Above this a line loses its end. It is no longer valid then, and whoever reads it can tell.
    var limit = 48 << 20
    private var pending = Data()

    init(limit: Int = 48 << 20) { self.limit = limit }

    mutating func append(_ chunk: Data) -> [Data] {
        var lines: [Data] = []
        var rest = chunk[...]
        while let end = rest.firstIndex(of: 0x0A) {
            keep(rest[..<end])
            if !pending.isEmpty { lines.append(pending) }
            pending = Data()
            rest = rest[rest.index(after: end)...]
        }
        keep(rest)
        return lines
    }

    /// What was left without an end of line.
    mutating func finish() -> Data? {
        defer { pending = Data() }
        return pending.isEmpty ? nil : pending
    }

    private mutating func keep(_ piece: Data) { pending.append(piece.prefix(limit - pending.count)) }
}
