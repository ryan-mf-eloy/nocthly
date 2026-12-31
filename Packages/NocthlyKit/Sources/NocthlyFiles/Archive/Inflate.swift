import NocthlyCore

/// Opens DEFLATE data, RFC 1951, and stops at the size it is told: a small file can unfold into gigabytes.
struct Inflate {
    private struct Table {
        /// The symbol and the length of each code, for every ending of the bits after it.
        var entries: [UInt16]
        var width: Int

        init(lengths: ArraySlice<UInt8>) throws {
            var counts = [Int](repeating: 0, count: 16)
            for length in lengths { counts[Int(length)] += 1 }
            counts[0] = 0
            width = max(counts.lastIndex { $0 > 0 } ?? 0, 1)
            entries = [UInt16](repeating: 0, count: 1 << width)
            var code = 0, next = [Int](repeating: 0, count: 16)
            for length in 1...15 {
                code = (code + counts[length - 1]) << 1
                next[length] = code
                // More codes than fit in their length.
                guard code + counts[length] <= 1 << length else { throw FileReadingError.damaged }
            }
            for (symbol, length) in lengths.enumerated() where length > 0 {
                let length = Int(length)
                var index = Self.reversed(next[length], length)
                next[length] += 1
                let entry = UInt16(symbol) << 4 | UInt16(length)
                while index < entries.count {
                    entries[index] = entry
                    index += 1 << length
                }
            }
        }

        private static func reversed(_ code: Int, _ length: Int) -> Int {
            var code = code, result = 0
            for _ in 0..<length {
                result = result << 1 | code & 1
                code >>= 1
            }
            return result
        }
    }

    private static let lengthBases = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lengthBits = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distanceBases = [
        1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
    ]
    private static let distanceBits = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    private static let codeOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    private let input: ArraySlice<UInt8>
    private let limit: Int
    private let pace: Pace
    private var position: Int
    private var bits: UInt64 = 0
    private var available = 0
    private var output: [UInt8] = []

    private init(_ input: ArraySlice<UInt8>, limit: Int, pace: Pace) {
        self.input = input
        self.limit = limit
        self.pace = pace
        position = input.startIndex
    }

    /// - Returns: at most `limit` bytes, and whether that was all.
    static func expand(_ input: ArraySlice<UInt8>, limit: Int, pace: Pace = Pace()) throws -> (bytes: [UInt8], isWhole: Bool) {
        var inflate = Inflate(input, limit: limit, pace: pace)
        let isWhole = try inflate.run()
        return (inflate.output, isWhole)
    }

    private mutating func run() throws -> Bool {
        output.reserveCapacity(min(limit, input.count * 4))
        var isLast = false
        while !isLast {
            try pace.check()
            isLast = try take(1) == 1
            let isWithin = switch try take(2) {
            case 0: try copyStored()
            case 1: try decode(Self.fixed.literals, Self.fixed.distances)
            case 2: try decodeDynamic()
            default: throw FileReadingError.damaged
            }
            if !isWithin { return false }
        }
        return true
    }

    // MARK: Bits

    private mutating func fill() {
        while available <= 56, position < input.endIndex {
            bits |= UInt64(input[position]) << UInt64(available)
            position += 1
            available += 8
        }
    }

    private mutating func take(_ count: Int) throws -> Int {
        guard count > 0 else { return 0 }
        if available < count { fill() }
        guard available >= count else { throw FileReadingError.damaged }
        let value = Int(bits & (1 << UInt64(count) - 1))
        bits >>= UInt64(count)
        available -= count
        return value
    }

    private mutating func symbol(_ table: Table) throws -> Int {
        if available < table.width { fill() }
        let entry = table.entries[Int(truncatingIfNeeded: bits) & (table.entries.count - 1)]
        let length = Int(entry & 15)
        guard length > 0, length <= available else { throw FileReadingError.damaged }
        bits >>= UInt64(length)
        available -= length
        return Int(entry >> 4)
    }

    // MARK: Blocks. Each says whether the limit let all of it through.

    private mutating func copyStored() throws -> Bool {
        let odd = available % 8
        _ = try take(odd)
        let length = try take(16), check = try take(16)
        guard length == ~check & 0xFFFF else { throw FileReadingError.damaged }
        // Whole bytes that were read ahead go back.
        position -= available / 8
        bits = 0
        available = 0
        guard position + length <= input.endIndex else { throw FileReadingError.damaged }
        let taken = min(length, limit - output.count)
        output += input[position..<position + taken]
        position += length
        return taken == length
    }

    private static let fixed: (literals: Table, distances: Table) = {
        let literals = [UInt8](repeating: 8, count: 144) + [UInt8](repeating: 9, count: 112) + [UInt8](repeating: 7, count: 24) + [UInt8](repeating: 8, count: 8)
        // Both are complete codes, so neither can fail.
        guard let first = try? Table(lengths: literals[...]), let second = try? Table(lengths: [UInt8](repeating: 5, count: 32)[...]) else {
            preconditionFailure("The fixed codes of DEFLATE are valid")
        }
        return (first, second)
    }()

    private mutating func decodeDynamic() throws -> Bool {
        let literalCount = try take(5) + 257, distanceCount = try take(5) + 1, codeCount = try take(4) + 4
        var codeLengths = [UInt8](repeating: 0, count: 19)
        for index in 0..<codeCount { codeLengths[Self.codeOrder[index]] = UInt8(try take(3)) }
        let codes = try Table(lengths: codeLengths[...])
        var lengths: [UInt8] = []
        while lengths.count < literalCount + distanceCount {
            let code = try symbol(codes)
            switch code {
            case 0...15: lengths.append(UInt8(code))
            case 16:
                guard let last = lengths.last else { throw FileReadingError.damaged }
                lengths += [UInt8](repeating: last, count: try take(2) + 3)
            case 17: lengths += [UInt8](repeating: 0, count: try take(3) + 3)
            default: lengths += [UInt8](repeating: 0, count: try take(7) + 11)
            }
        }
        guard lengths.count == literalCount + distanceCount else { throw FileReadingError.damaged }
        return try decode(Table(lengths: lengths[..<literalCount]), Table(lengths: lengths[literalCount...]))
    }

    private mutating func decode(_ literals: Table, _ distances: Table) throws -> Bool {
        while true {
            let symbol = try symbol(literals)
            if symbol < 256 {
                guard output.count < limit else { return false }
                output.append(UInt8(symbol))
                continue
            }
            if symbol == 256 { return true }
            guard symbol - 257 < Self.lengthBases.count else { throw FileReadingError.damaged }
            let length = Self.lengthBases[symbol - 257] + (try take(Self.lengthBits[symbol - 257]))
            let code = try self.symbol(distances)
            guard code < Self.distanceBases.count else { throw FileReadingError.damaged }
            let distance = Self.distanceBases[code] + (try take(Self.distanceBits[code]))
            guard distance <= output.count else { throw FileReadingError.damaged }
            let taken = min(length, limit - output.count)
            for _ in 0..<taken { output.append(output[output.count - distance]) }
            if taken < length { return false }
        }
    }
}
