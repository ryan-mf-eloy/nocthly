import Foundation
import Testing

@Suite struct FieldTests {
    /// The placeholder of AppKit moves and is cut when a field gets the keyboard. `NLineField` draws its own.
    @Test func everyFieldOfTheAppDrawsItsOwnPlaceholder() throws {
        let package = URL(filePath: #filePath).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let sources = package.appending(path: "Sources")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        let raw = try files.filter { $0.pathExtension == "swift" }.filter { file in
            try String(contentsOf: file, encoding: .utf8).firstRange(of: /(^|[^A-Za-z])(TextField|SecureField)\(/) != nil
        }
        // Finding none would only mean that nothing was looked at.
        #expect(raw.map(\.lastPathComponent) == ["NLineField.swift"])
    }
}
