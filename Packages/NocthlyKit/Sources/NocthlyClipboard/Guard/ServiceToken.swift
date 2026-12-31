/// Keys and tokens of services, by how each service starts them. The lengths are minimums, below the real ones, because
/// services change them.
enum ServiceToken {
    static func isPresent(in bytes: [UInt8]) -> Bool {
        bytes.indices.contains { index in
            let first = bytes[index], candidates = shapes[Int(first)]
            guard !candidates.isEmpty || first.isDigit || first == UInt8(ascii: "e") else { return false }
            // In the middle of a word, or of an image written as text, it is only a coincidence.
            if index > 0 {
                let before = bytes[index - 1]
                guard !Body.word.contains(before), before != UInt8(ascii: "+") else { return false }
                if before == UInt8(ascii: "/") { return candidates.contains { $0.isAddress && $0.matches(bytes, at: index) } }
            }
            return candidates.contains { $0.matches(bytes, at: index) } || isWebToken(bytes, at: index)
                || isAmazonKey(bytes, at: index) || isBot(bytes, at: index)
        }
    }

    /// JSON in base64, three times over: a header, what it says and the signature. The parts are read one by one, since what
    /// comes after can be the rest of a long line.
    private static func isWebToken(_ bytes: [UInt8], at start: Int) -> Bool {
        guard bytes[start...].starts(with: "eyJ".utf8) else { return false }
        var index = start
        for part in 1...3 {
            let end = bytes[index...].prefix(while: Body.word.contains).endIndex
            guard end - index >= 10, part == 3 || end < bytes.count && bytes[end] == UInt8(ascii: ".") else { return false }
            index = end + 1
        }
        return true
    }

    private static func isAmazonKey(_ bytes: [UInt8], at start: Int) -> Bool {
        guard ["AKIA", "ASIA", "ABIA", "ACCA"].contains(where: { bytes[start...].starts(with: $0.utf8) }) else { return false }
        let rest = bytes[(start + 4)...].prefix(while: Body.word.contains)
        return rest.count == 16 && rest.allSatisfy { $0.isUpper || $0.isDigit } && rest.contains { $0.isDigit }
    }

    /// "123456789:AA…", of a bot of Telegram.
    private static func isBot(_ bytes: [UInt8], at start: Int) -> Bool {
        guard bytes[start].isDigit else { return false }
        let digits = bytes[start...].prefix { $0.isDigit }
        guard (8...12).contains(digits.count), bytes[digits.endIndex...].starts(with: ":AA".utf8) else { return false }
        return bytes[(digits.endIndex + 1)...].prefix(while: Body.word.contains).count >= 33
    }

    private enum Body {
        case alphanumeric, hex
        /// With `-` and `_`.
        case word
        /// And with `.`, `/`, `+` and `=`, which only join parts.
        case wide

        func contains(_ byte: UInt8) -> Bool {
            switch self {
            case .hex: byte.isHex
            case .alphanumeric: byte.isAlphanumeric
            case .word: byte.isAlphanumeric || byte == UInt8(ascii: "-") || byte == UInt8(ascii: "_")
            case .wide: Self.word.contains(byte) || "./+=".utf8.contains(byte)
            }
        }
    }

    private struct Shape {
        let start: [UInt8]
        let body: Body
        let minimum: Int
        /// The start is a site, and the rest the secret part of its address.
        var isAddress: Bool { start.contains(UInt8(ascii: "/")) }

        init(_ start: String, _ body: Body, _ minimum: Int) {
            self.start = Array(start.utf8)
            self.body = body
            self.minimum = minimum
        }

        func matches(_ bytes: [UInt8], at index: Int) -> Bool {
            guard bytes[index...].starts(with: start) else { return false }
            // Enough to tell. All of it could be the rest of a long line, again for each start in it.
            let rest = bytes[(index + start.count)...].prefix(128).prefix(while: body.contains)
            // "sk-ant-xxxxxxxxxxxx" in a manual is not a key.
            return rest.count >= minimum && rest.reduce(UInt128(0)) { $0 | 1 << UInt128($1) }.nonzeroBitCount >= min(8, minimum / 2)
        }
    }

    /// By the first byte.
    private static let shapes: [[Shape]] = {
        var table = [[Shape]](repeating: [], count: 256)
        for shape in all { table[Int(shape.start[0])].append(shape) }
        return table
    }()

    private static let all: [Shape] = [
        // AI
        Shape("sk-ant-", .word, 20), Shape("sk-proj-", .word, 20), Shape("sk-svcacct-", .word, 20), Shape("sk-admin-", .word, 20),
        Shape("sk-or-", .word, 20), Shape("sk-", .alphanumeric, 32), Shape("gsk_", .alphanumeric, 32), Shape("xai-", .alphanumeric, 40),
        Shape("pplx-", .alphanumeric, 32), Shape("hf_", .alphanumeric, 30), Shape("r8_", .alphanumeric, 30), Shape("nvapi-", .word, 40),
        Shape("lsv2_", .word, 32), Shape("tvly-", .word, 24), Shape("fc-", .hex, 32),
        // Code and hosting
        Shape("ghp_", .alphanumeric, 30), Shape("gho_", .alphanumeric, 30), Shape("ghu_", .alphanumeric, 30),
        Shape("ghs_", .alphanumeric, 30), Shape("ghr_", .alphanumeric, 30), Shape("github_pat_", .word, 40),
        Shape("glpat-", .word, 20), Shape("gldt-", .word, 20), Shape("glrt-", .word, 20), Shape("glptt-", .word, 20),
        Shape("glsoat-", .word, 20), Shape("glcbt-", .word, 20), Shape("fm2_", .wide, 60), Shape("pul-", .hex, 40),
        Shape("ATATT3", .wide, 60), Shape("ATBB", .alphanumeric, 28), Shape("npm_", .alphanumeric, 30), Shape("pypi-", .word, 50),
        Shape("rubygems_", .hex, 40), Shape("dckr_pat_", .word, 20), Shape("dckr_oat_", .word, 20), Shape("sntrys_", .wide, 40),
        Shape("sntryu_", .hex, 40), Shape("glsa_", .word, 32), Shape("glc_", .wide, 40), Shape("NRAK-", .alphanumeric, 24),
        Shape("sbp_", .hex, 32), Shape("sb_secret_", .word, 20), Shape("dop_v1_", .hex, 40), Shape("doo_v1_", .hex, 40),
        Shape("hvs.", .word, 24), Shape("hvb.", .word, 24), Shape("dapi", .hex, 32), Shape("PMAK-", .word, 40),
        Shape("tskey-", .word, 20), Shape("dt0c01.", .wide, 60), Shape("phx_", .alphanumeric, 40),
        // Clouds
        Shape("AIza", .word, 35), Shape("GOCSPX-", .word, 20), Shape("ya29.", .word, 30),
        // Work
        Shape("xoxb-", .word, 20), Shape("xoxp-", .word, 20), Shape("xoxa-", .word, 20), Shape("xoxe-", .word, 20),
        Shape("xoxe.", .wide, 20), Shape("xoxr-", .word, 20), Shape("xoxs-", .word, 20), Shape("xoxc-", .word, 20), Shape("xoxd-", .wide, 20),
        Shape("xapp-", .word, 20), Shape("hooks.slack.com/services/", .wide, 30), Shape("hooks.slack.com/triggers/", .wide, 30),
        Shape("discord.com/api/webhooks/", .wide, 60), Shape("ntn_", .alphanumeric, 40), Shape("secret_", .alphanumeric, 40),
        Shape("lin_api_", .alphanumeric, 32), Shape("lin_oauth_", .alphanumeric, 32), Shape("figd_", .word, 32),
        Shape("pat-na1-", .word, 36), Shape("pat-eu1-", .word, 36),
        // Payments, shops and messages
        Shape("sk_live_", .alphanumeric, 10), Shape("sk_test_", .alphanumeric, 10), Shape("rk_live_", .alphanumeric, 10),
        Shape("rk_test_", .alphanumeric, 10), Shape("whsec_", .wide, 24), Shape("APP_USR-", .word, 40), Shape("$aact_", .wide, 40),
        Shape("shpat_", .hex, 32), Shape("shpca_", .hex, 32), Shape("shppa_", .hex, 32), Shape("shpss_", .hex, 32),
        Shape("sq0atp-", .word, 20), Shape("sq0csp-", .word, 40), Shape("SG.", .wide, 50), Shape("xkeysib-", .word, 60),
        Shape("key-", .hex, 32), Shape("SK", .hex, 32), Shape("EAA", .alphanumeric, 80),
        // Vaults and keys of people
        Shape("A3-", .word, 26), Shape("ops_eyJ", .wide, 100), Shape("AGE-SECRET-KEY-1", .alphanumeric, 50),
    ]
}
