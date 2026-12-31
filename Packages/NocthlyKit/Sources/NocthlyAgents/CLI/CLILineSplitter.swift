/// Cuts a byte stream into lines, whatever the size of the pieces it arrives in.
struct CLILineSplitter {
    /// A line longer than this is dropped: it is not a message any of the protocols would send.
    let limit: Int
    private var pending: [UInt8] = []
    private var skipping = false

    init(limit: Int = 64 << 20) { self.limit = limit }

    mutating func append(_ bytes: ArraySlice<UInt8>) -> [String] {
        var lines: [String] = []
        var rest = bytes
        while let newline = rest.firstIndex(of: 0x0A) {
            take(rest[rest.startIndex..<newline])
            if let line = finishLine() { lines.append(line) }
            rest = rest[(newline + 1)...]
        }
        take(rest)
        return lines
    }

    /// The last line, when the stream ends without a newline.
    mutating func finish() -> String? { finishLine() }

    private mutating func take(_ bytes: ArraySlice<UInt8>) {
        guard !skipping else { return }
        if pending.count + bytes.count > limit {
            pending = []
            skipping = true
        } else {
            pending.append(contentsOf: bytes)
        }
    }

    private mutating func finishLine() -> String? {
        defer {
            pending.removeAll(keepingCapacity: pending.count < 1 << 20)
            skipping = false
        }
        if skipping { return nil }
        if pending.last == 0x0D { pending.removeLast() }
        return pending.isEmpty ? nil : String(decoding: pending, as: UTF8.self)
    }
}
