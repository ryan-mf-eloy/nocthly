/// Finds the app a process works for: first by what macOS documents, and by what it does not only where nothing else tells.
struct ProcessOwner: Sendable {
    /// The bundle around the program, as code signing knows it.
    var path: @Sendable (_ pid: Int32) -> String?
    var bundleID: @Sendable (_ bundlePath: String) -> String?
    var parent: @Sendable (_ pid: Int32) -> Int32?
    /// The bundle id of a running app; `nil` for anything else.
    var app: @Sendable (_ pid: Int32) -> String?
    /// The process macOS holds responsible for another. `nil` where macOS does not tell.
    var responsible: (@Sendable (_ pid: Int32) -> Int32?)?

    /// - Parameter process: its own bundle id.
    func find(for pid: Int32, _ process: String?) -> String? {
        if let app = path(pid).flatMap(Self.outermostApp).flatMap(bundleID) { return app }
        var ancestor = pid
        // A shell or two may stand between. The first process of the system is where every line ends.
        for _ in 0..<8 {
            guard let next = parent(ancestor), next > 1, next != ancestor else { break }
            if let app = app(next) { return app }
            ancestor = next
        }
        // Services of the system, such as the one that plays the sound of every app with a web page, belong to nobody by
        // place or by birth.
        guard let responsible else { return process?.hasPrefix("com.apple.WebKit.") == true ? "com.apple.Safari" : nil }
        guard let owner = responsible(pid), owner > 1, owner != pid else { return nil }
        return app(owner)
    }

    /// "/Applications/A.app/Contents/Frameworks/B.app" is part of A.
    static func outermostApp(of path: String) -> String? {
        let parts = path.split(separator: "/")
        return parts.firstIndex { $0.hasSuffix(".app") }.map { "/" + parts[...$0].joined(separator: "/") }
    }
}
