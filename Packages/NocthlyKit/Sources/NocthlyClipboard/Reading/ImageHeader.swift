import Foundation

/// The size of a picture, from the first bytes of its file. Nothing is decoded.
enum ImageHeader {
    struct Size: Hashable, Sendable {
        var width: Int
        var height: Int
    }

    static func size(of data: Data) -> Size? {
        let bytes = ByteReader(data)
        let size: Size? = switch (bytes[0], bytes[1]) {
        case (0x89, 0x50): png(bytes)
        case (0xFF, 0xD8): jpeg(bytes)
        case (0x47, 0x49): gif(bytes)
        case (0x49, 0x49), (0x4D, 0x4D): tiff(bytes, from: 0)?.size
        default: nil
        }
        return size.flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil }
    }

    private static func png(_ bytes: ByteReader) -> Size? {
        guard let width = bytes.number(at: 16, length: 4), let height = bytes.number(at: 20, length: 4) else { return nil }
        return Size(width: width, height: height)
    }

    private static func gif(_ bytes: ByteReader) -> Size? {
        guard let width = bytes.number(at: 6, length: 2, isLittle: true), let height = bytes.number(at: 8, length: 2, isLittle: true) else { return nil }
        return Size(width: width, height: height)
    }

    /// Goes from segment to segment until the one that starts the picture. A photo may be stored lying down, and then says so.
    private static func jpeg(_ bytes: ByteReader) -> Size? {
        var position = 2, isTurned = false
        while bytes[position] == 0xFF, let marker = bytes[position + 1] {
            // Fillers have no length.
            guard marker != 0xFF else { position += 1; continue }
            guard let length = bytes.number(at: position + 2, length: 2), length >= 2 else { return nil }
            if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) {
                guard let height = bytes.number(at: position + 5, length: 2), let width = bytes.number(at: position + 7, length: 2) else { return nil }
                return isTurned ? Size(width: height, height: width) : Size(width: width, height: height)
            }
            if marker == 0xE1, bytes.number(at: position + 4, length: 4) == 0x4578_6966 {
                isTurned = tiff(bytes, from: position + 10)?.isTurned ?? false
            }
            position += 2 + length
        }
        return nil
    }

    /// The first picture of a TIFF. The camera writes a JPEG's orientation in this format too.
    private static func tiff(_ bytes: ByteReader, from start: Int) -> (size: Size?, isTurned: Bool)? {
        let isLittle = bytes[start] == 0x49
        func number(_ position: Int, _ length: Int) -> Int? { bytes.number(at: start + position, length: length, isLittle: isLittle) }
        guard number(2, 2) == 42, let directory = number(4, 4), let count = number(directory, 2) else { return nil }
        var width: Int?, height: Int?, orientation = 1
        for index in 0..<count {
            let entry = directory + 2 + index * 12
            guard let tag = number(entry, 2), let kind = number(entry + 2, 2) else { break }
            // 3 is a short number, and it is at the start of the four bytes.
            let value = number(entry + 8, kind == 3 ? 2 : 4)
            switch tag {
            case 0x100: width = value
            case 0x101: height = value
            case 0x112: orientation = value ?? 1
            default: break
            }
        }
        let isTurned = (5...8).contains(orientation)
        guard let width, let height else { return (nil, isTurned) }
        return (isTurned ? Size(width: height, height: width) : Size(width: width, height: height), isTurned)
    }
}

/// Reads numbers without ever going past the end.
private struct ByteReader {
    private let data: Data
    init(_ data: Data) { self.data = data }

    subscript(position: Int) -> UInt8? {
        position >= 0 && position < data.count ? data[data.startIndex + position] : nil
    }

    func number(at position: Int, length: Int, isLittle: Bool = false) -> Int? {
        guard position >= 0, position <= data.count - length else { return nil }
        let bytes = (0..<length).map { Int(data[data.startIndex + position + $0]) }
        return (isLittle ? bytes.reversed() : bytes).reduce(0) { $0 << 8 | $1 }
    }
}
