import Foundation
import Testing

@Suite("Nothing escapes the stealth windows")
struct SourceScanTests {
    /// …/Packages/NocthlyKit/Tests/NocthlyNotchTests/SourceScanTests.swift
    static let package = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let repository = package.deletingLastPathComponent().deletingLastPathComponent()

    static func swiftFiles(under folder: URL) -> [URL] {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return files.filter { $0.pathExtension == "swift" && !$0.pathComponents.contains("nocthly-snapshots") }
    }

    @Test func onlyTheFactoryCreatesWindowsAndNobodyUsesSystemPopups() throws {
        let package = Self.swiftFiles(under: Self.package.appending(path: "Sources"))
        let app = Self.swiftFiles(under: Self.repository.appending(path: "App"))
        // An empty list would make this test pass for the wrong reason.
        try #require(package.contains { $0.lastPathComponent == "StealthWindowFactory.swift" })
        try #require(!app.isEmpty)

        let problems = try (package + app).flatMap { file in
            SourceScanner.problems(
                in: try String(contentsOf: file, encoding: .utf8), file: file.lastPathComponent,
                isFactory: file.lastPathComponent == "StealthWindowFactory.swift"
            )
        }
        #expect(problems.isEmpty, "\(problems.sorted().joined(separator: "\n"))")
    }

    @Test(arguments: [
        "let w = NSWindow(contentRect: r)", "NSPanel (contentRect: r)", "let w: NSWindow = .init(contentRect: r)",
        "final class Mine: NSPanel {", "class Mine: NSWindow, NSWindowDelegate {",
        "Menu { Text(a) }", "Menu(title) { }", "NSMenu(title: t)", "view.contextMenu { }", "view.pickerStyle(.menu)",
        "view.popover(isPresented: $p) { }", "view\n    .alert(t, isPresented: $p) { }", "view.sheet(item: $i) { }",
        "view.help(t)", "button.toolTip = t", "NSAlert()", "UNUserNotificationCenter.current()", "WindowGroup { }",
    ])
    func finds(code: String) {
        #expect(!SourceScanner.problems(in: "import AppKit\n" + code, file: "a.swift").isEmpty)
    }

    @Test(arguments: [
        "NMenu(items) { }", "NMenu { }", "let panel = NotchPanel(frame: f, hiddenFromCapture: true)", "func open(in window: NSWindow) { }",
        "final class Owner: NSObject, NSWindowDelegate { var w: NSWindow }", "case .alert: break", "// NSWindow(contentRect: r)",
        "/* .popover( /* nested */ .sheet( */ let a = 1", "let text = \"Menu { NSPanel(\"", "let text = \"\"\"\n.alert(\n\"\"\"",
        "let pattern = /[\"']/\nlet other = 1", "mainMenu.items", "KeyMenu(a)",
    ])
    func ignores(code: String) {
        #expect(SourceScanner.problems(in: code, file: "a.swift").isEmpty)
    }

    @Test func aStrayQuoteDoesNotHideTheRestOfTheFile() {
        let source = "let pattern = /[\"']/\n// it's \"fine\nlet w = NSWindow(contentRect: r)"
        #expect(SourceScanner.problems(in: source, file: "a.swift") == ["a.swift:3 creates a window"])
    }

    @Test func theFactoryIsStillNotAllowedToUseMenus() {
        #expect(SourceScanner.problems(in: "NSPanel(contentRect: r)", file: "f", isFactory: true).isEmpty)
        #expect(!SourceScanner.problems(in: "NSMenu(title: t)", file: "f", isFactory: true).isEmpty)
    }
}
