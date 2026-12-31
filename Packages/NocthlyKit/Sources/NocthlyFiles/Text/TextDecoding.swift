import Foundation

/// Text files say nothing about how they were written, so their bytes decide.
enum TextDecoding {
    static func text(_ bytes: some Collection<UInt8>) -> String {
        let data = Data(bytes)
        switch (data.first, data.dropFirst().first) {
        case (0xFF?, 0xFE?): return String(data: data.dropFirst(2).evenPrefix, encoding: .utf16LittleEndian) ?? ""
        case (0xFE?, 0xFF?): return String(data: data.dropFirst(2).evenPrefix, encoding: .utf16BigEndian) ?? ""
        default: break
        }
        let body = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        // The end may have been cut in the middle of a character.
        for missing in 0..<4 where missing <= body.count {
            if let text = String(validating: body.dropLast(missing), as: UTF8.self) { return text }
        }
        // What Windows writes in the languages of the west. A few of its bytes mean nothing, and Latin 1 takes them all.
        return String(data: body, encoding: .windowsCP1252) ?? String(data: body, encoding: .isoLatin1) ?? ""
    }

    /// Whether the start of a file reads as text.
    static func isText(_ head: Data) -> Bool {
        if head.starts(with: [0xFF, 0xFE]) || head.starts(with: [0xFE, 0xFF]) { return true }
        // Tab, new lines, form feed and escape are the only control characters of texts.
        let odd = head.count { $0 < 32 && ![9, 10, 12, 13, 27].contains($0) || $0 == 127 }
        return !head.contains(0) && odd * 50 <= head.count
    }
}

private extension Data {
    var evenPrefix: Data { Data(prefix(count / 2 * 2)) }
}
