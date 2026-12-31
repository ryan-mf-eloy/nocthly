/// A process known to Core Audio.
struct AudioProcess: Hashable, Sendable {
    /// Its audio object.
    var id: UInt32
    var pid: Int32
    var bundleID: String?
    /// Bundle id of the app that answers for a helper which has an identity of its own, such as Safari for WebKit's
    /// media process.
    var owner: String?
    var isRunningInput: Bool
    var isRunningOutput: Bool

    init(
        id: UInt32, pid: Int32, bundleID: String?, owner: String? = nil,
        isRunningInput: Bool = false, isRunningOutput: Bool = false
    ) {
        self.id = id
        self.pid = pid
        self.bundleID = bundleID
        self.owner = owner
        self.isRunningInput = isRunningInput
        self.isRunningOutput = isRunningOutput
    }

    /// Whether the process is the app, one of its helpers or a child of it.
    func belongs(to app: String) -> Bool {
        [bundleID, owner].contains { $0.map { Self.isSameOrHelper($0, of: app) } ?? false }
            || bundleID.map { MeetingApps.daemons(of: app).contains($0) } ?? false
    }

    /// "com.google.Chrome.helper" is part of "com.google.Chrome"; "com.google.ChromeCanary" is not.
    static func isSameOrHelper(_ bundleID: String, of app: String) -> Bool {
        bundleID == app || bundleID.hasPrefix(app + ".")
    }
}

/// Chooses what a tap listens to.
struct TapPlanner: Sendable {
    enum Plan: Hashable, Sendable {
        /// The app has nothing to listen to yet.
        case wait
        case processes(Set<UInt32>)
        case everythingExcept(Set<UInt32>)
    }

    /// `nil` listens to everything but this process.
    var app: String?
    var ownPID: Int32
    /// Leaves out processes that play nothing. A tap that includes a browser's idle helpers can fail to start.
    var onlyPlaying = false

    func plan(for processes: [AudioProcess]) -> Plan {
        guard let app else { return .everythingExcept(Set(processes.filter { $0.pid == ownPID }.map(\.id))) }
        let chosen = members(of: app, in: processes).filter { !onlyPlaying || $0.isRunningOutput }
        return chosen.isEmpty ? .wait : .processes(Set(chosen.map(\.id)))
    }

    /// Whether anything the tap should hear is playing.
    func isPlaying(_ processes: [AudioProcess]) -> Bool {
        let heard = app.map { members(of: $0, in: processes) } ?? processes.filter { $0.pid != ownPID }
        return heard.contains(where: \.isRunningOutput)
    }

    private func members(of app: String, in processes: [AudioProcess]) -> [AudioProcess] {
        processes.filter { $0.pid != ownPID && $0.belongs(to: app) }
    }

    /// A tap keeps the processes it was built with. Processes that quit do no harm; new ones would go unheard.
    static func needsRebuild(from current: Plan, to next: Plan) -> Bool {
        switch (current, next) {
        case (.processes(let old), .processes(let new)): !new.isSubset(of: old)
        case (.processes, .wait): false
        default: current != next
        }
    }
}
