/// The number of a payment card: of a known brand, grouped as cards are, and with the right check digit.
enum CardNumber {
    static func isPresent(in bytes: [UInt8]) -> Bool {
        var index = 0
        while let start = bytes[index...].firstIndex(where: \.isDigit) {
            let (groups, end) = groups(in: bytes, from: start)
            if isApart(start..<end, in: bytes), isCard(groups) { return true }
            // "4111 1111 1111 1111 12/30 123", all that is written on it in one line.
            if groups.count > 4, groups[4].count == 2, isApart(start..<groups[3].endIndex, in: bytes), isCard(Array(groups.prefix(4))) { return true }
            index = end
        }
        return false
    }

    /// Digits with a space, two, a hyphen or a dot between them, the same from the first to the last.
    private static func groups(in bytes: [UInt8], from start: Int) -> (groups: [ArraySlice<UInt8>], end: Int) {
        var groups: [ArraySlice<UInt8>] = [], index = start, sign: ArraySlice<UInt8>?
        while true {
            let group = bytes[index...].prefix(while: \.isDigit)
            groups.append(group)
            let between = bytes[group.endIndex...].prefix(3).prefix { " -.".utf8.contains($0) }, next = between.endIndex
            guard next < bytes.count, bytes[next].isDigit, sign == nil || sign == between,
                  between.count == 1 || between.elementsEqual("  ".utf8)
            else { return (groups, group.endIndex) }
            sign = between
            index = next
        }
    }

    /// Not a piece of an address, of a decimal number or of a longer code.
    private static func isApart(_ range: Range<Int>, in bytes: [UInt8]) -> Bool {
        if range.lowerBound > 0 {
            let before = bytes[range.lowerBound - 1]
            if before.isAlphanumeric || "/.,_=&#+-".utf8.contains(before) { return false }
        }
        guard range.upperBound < bytes.count else { return true }
        let after = bytes[range.upperBound]
        if after.isAlphanumeric || "/_=&-".utf8.contains(after) { return false }
        guard ".,".utf8.contains(after), range.upperBound + 1 < bytes.count else { return true }
        return !bytes[range.upperBound + 1].isDigit
    }

    private static func isCard(_ groups: [ArraySlice<UInt8>]) -> Bool {
        let layout = groups.map(\.count), digits = groups.flatMap { $0.map { Int($0) - 0x30 } }
        guard [[16], [4, 4, 4, 4], [15], [4, 6, 5], [14], [4, 6, 4], [19], [4, 4, 4, 4, 3], [6, 13]].contains(layout),
              isOfABrand(digits), Set(digits).count > 1, !isCompany(digits)
        else { return false }
        // Luhn: every second digit from the end counts twice.
        let sum = digits.reversed().enumerated().reduce(0) { sum, digit in
            guard digit.offset % 2 == 1 else { return sum + digit.element }
            return sum + (digit.element > 4 ? digit.element * 2 - 9 : digit.element * 2)
        }
        return sum % 10 == 0
    }

    private static func isOfABrand(_ digits: [Int]) -> Bool {
        let start = digits.prefix(4).reduce(0) { $0 * 10 + $1 }
        return switch digits.count {
        // Visa, Mastercard, JCB, Discover, UnionPay, Elo and Hipercard.
        case 16:
            digits[0] == 4 || (5100...5599).contains(start) || (2221...2720).contains(start) || (3528...3589).contains(start)
                || start == 6011 || (6440...6599).contains(start) || (6200...6299).contains(start)
                || (5090...5099).contains(start) || [5041, 5066, 5067, 6277, 6362, 6363, 6370, 6062].contains(start)
        case 15: start / 100 == 34 || start / 100 == 37
        case 14: (3000...3059).contains(start) || start / 100 == 36 || start / 100 == 38
        case 19: (6200...6299).contains(start)
        default: false
        }
    }

    /// The CNPJ of a company in Brazil has the 14 digits of a Diners, and one in ten passes for one. It has two check digits.
    private static func isCompany(_ digits: [Int]) -> Bool {
        guard digits.count == 14 else { return false }
        return [12, 13].allSatisfy { place in
            let sum = digits[..<place].reversed().enumerated().reduce(0) { $0 + $1.element * ($1.offset % 8 + 2) }
            return digits[place] == (sum % 11 < 2 ? 0 : 11 - sum % 11)
        }
    }
}
