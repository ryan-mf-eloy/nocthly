import Foundation

enum AudioFileName {
    /// "others.m4a", then "others-2.m4a", …
    static func next(for source: String, taken: Set<String>) -> String {
        let first = "\(source).m4a"
        guard taken.contains(first) else { return first }
        var number = 2
        while taken.contains("\(source)-\(number).m4a") { number += 1 }
        return "\(source)-\(number).m4a"
    }
}
