import Foundation
import NocthlyCore

/// The entries of a ZIP file, read one at a time and never written to the disk.
struct ZipArchive {
    struct Entry: Hashable, Sendable {
        var name: String
        var method: Int
        var isEncrypted: Bool
        var compressedSize: Int
        /// What the file says. Only a hint: the limits count what really comes out.
        var size: Int
        fileprivate var offset: Int
    }

    private static let maximumEntries = 20_000

    private(set) var entries: [String: Entry] = [:]
    private let data: Data
    private let pace: Pace

    init(_ data: Data, pace: Pace = Pace()) throws {
        // Indices of a slice do not begin at zero.
        self.data = data.startIndex == 0 ? data : Data(data)
        self.pace = pace
        try readDirectory()
    }

    var names: [String] { entries.values.map(\.name) }

    func has(_ name: String) -> Bool { entries[Self.key(name)] != nil }

    /// - Parameter limit: bytes. What is beyond it stays unread, and `isWhole` is false.
    /// - Returns: `nil` when there is no such entry.
    func read(_ name: String, limit: Int) throws -> (bytes: [UInt8], isWhole: Bool)? {
        guard let entry = entries[Self.key(name)] else { return nil }
        guard !entry.isEncrypted else { throw FileReadingError.locked }
        guard number(entry.offset, 4) == 0x0403_4B50, let nameLength = number(entry.offset + 26, 2), let extraLength = number(entry.offset + 28, 2)
        else { throw FileReadingError.damaged }
        let start = entry.offset + 30 + nameLength + extraLength
        guard entry.compressedSize >= 0, start <= data.count, entry.compressedSize <= data.count - start else { throw FileReadingError.damaged }
        switch entry.method {
        case 0:
            let taken = min(entry.compressedSize, limit)
            return ([UInt8](data[start..<start + taken]), taken == entry.compressedSize)
        case 8: return try Inflate.expand([UInt8](data[start..<start + entry.compressedSize])[...], limit: limit, pace: pace)
        default: throw FileReadingError.damaged
        }
    }

    // MARK: Directory

    private mutating func readDirectory() throws {
        // The end record is the last thing in the file, before a comment of up to 64 KB.
        let earliest = max(0, data.count - 22 - 0xFFFF)
        guard data.count >= 22, let end = stride(from: data.count - 22, through: earliest, by: -1).first(where: { number($0, 4) == 0x0605_4B50 }),
              var count = number(end + 10, 2), var offset = number(end + 16, 4) else { throw FileReadingError.damaged }
        // The larger form, for sizes that do not fit, which some programs always write.
        if end >= 20, number(end - 20, 4) == 0x0706_4B50, let large = number(end - 12, 8), number(large, 4) == 0x0606_4B50,
           let realCount = number(large + 32, 8), let realOffset = number(large + 48, 8) {
            count = realCount
            offset = realOffset
        }
        guard count <= Self.maximumEntries else { throw FileReadingError.tooLarge(limit: ReadingLimits.document) }
        for _ in 0..<count {
            guard number(offset, 4) == 0x0201_4B50, let flags = number(offset + 8, 2), let method = number(offset + 10, 2),
                  var compressed = number(offset + 20, 4), var size = number(offset + 24, 4), let nameLength = number(offset + 28, 2),
                  let extraLength = number(offset + 30, 2), let commentLength = number(offset + 32, 2), var place = number(offset + 42, 4),
                  offset + 46 + nameLength + extraLength <= data.count else { throw FileReadingError.damaged }
            let name = String(decoding: data[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self)
            var extra = offset + 46 + nameLength
            let extraEnd = extra + extraLength
            while extra + 4 <= extraEnd, let kind = number(extra, 2), let length = number(extra + 2, 2) {
                var field = extra + 4
                if kind == 1 {
                    for keyPath in [\Sizes.size, \.compressed, \.offset] {
                        var sizes = Sizes(size: size, compressed: compressed, offset: place)
                        guard sizes[keyPath: keyPath] == 0xFFFF_FFFF, field + 8 <= extraEnd, let real = number(field, 8) else { continue }
                        sizes[keyPath: keyPath] = real
                        (size, compressed, place) = (sizes.size, sizes.compressed, sizes.offset)
                        field += 8
                    }
                }
                extra += 4 + length
            }
            // The first of two with one name is what other readers show.
            let entry = Entry(name: name, method: method, isEncrypted: flags & 1 == 1, compressedSize: compressed, size: size, offset: place)
            if entries[Self.key(name)] == nil { entries[Self.key(name)] = entry }
            offset += 46 + nameLength + extraLength + commentLength
        }
    }

    private struct Sizes { var size: Int, compressed: Int, offset: Int }

    /// Office compares the names of parts without case, and some programs begin them with a slash.
    private static func key(_ name: String) -> String {
        let name = name.replacingOccurrences(of: "\\", with: "/").lowercased()
        return name.hasPrefix("/") ? String(name.dropFirst()) : name
    }

    /// `nil` outside the file, and for numbers no file here can have.
    private func number(_ offset: Int, _ length: Int) -> Int? {
        guard offset >= 0, offset <= data.count - length else { return nil }
        var value: UInt64 = 0
        for index in 0..<length { value |= UInt64(data[offset + index]) << UInt64(8 * index) }
        return Int(exactly: value)
    }
}
