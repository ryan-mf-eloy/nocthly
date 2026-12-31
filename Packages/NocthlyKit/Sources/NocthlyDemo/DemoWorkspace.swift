import Foundation
import NocthlyCore

// Projects, what was copied and what is playing, for the demo and the tests.

extension DemoData {
    public static let launchProjectID = id(40)
    public static let clientProjectID = id(41)

    public static var projects: [Project] {
        [
            Project(
                id: launchProjectID, name: L("Lançamento 1.0", "Launch 1.0"), symbol: "airplane", colorHex: Project.colors[0],
                context: L("O app sai na quinta. NOC é o projeto no Linear.", "The app ships on Thursday. NOC is the project in Linear."),
                connections: [notionID, linearID], createdAt: now.addingTimeInterval(-864_000), updatedAt: now
            ),
            Project(
                id: clientProjectID, name: "Aurora", symbol: "building.2", colorHex: Project.colors[4],
                createdAt: now.addingTimeInterval(-432_000), updatedAt: now.addingTimeInterval(-86_400)
            ),
        ]
    }

    /// Bundle identifiers of the apps nothing is ever kept from.
    public static let passwordApps: Set<String> = ["com.apple.Passwords", "com.apple.keychainaccess"]

    public static var clips: [(clip: Clip, payload: ClipPayload)] {
        let mail = Clip.Source(bundleID: "com.apple.mail", name: "Mail"), safari = Clip.Source(bundleID: "com.apple.Safari", name: "Safari")
        let figma = Clip.Source(bundleID: "com.figma.Desktop", name: "Figma"), finder = Clip.Source(bundleID: "com.apple.finder", name: "Finder")
        let xcode = Clip.Source(bundleID: "com.apple.dt.Xcode", name: "Xcode")
        func clip(
            _ number: Int, _ kind: Clip.Kind, _ text: String, title: String? = nil, from source: Clip.Source, age: TimeInterval,
            pinned: Bool = false, formatted: Bool = false
        ) -> (Clip, ClipPayload) {
            let data = Data(text.utf8)
            return (
                Clip(
                    id: id(number), kind: kind, text: text, title: title, source: source, copiedAt: now.addingTimeInterval(-age),
                    isPinned: pinned, hasFormatting: formatted, byteCount: data.count
                ),
                ClipPayload(items: [.init(representations: [.init(type: "public.utf8-plain-text", data: data)])])
            )
        }
        return [
            clip(60, .text, L("Rua das Laranjeiras, 210, sala 4", "210 Orange Street, suite 4"), from: mail, age: 172_800, pinned: true),
            clip(61, .link, "https://developer.apple.com/design/human-interface-guidelines", title: "Human Interface Guidelines", from: safari, age: 60),
            clip(62, .color, "#B7B3F5", from: figma, age: 240),
            clip(63, .text, L(
                "Oi, Marina! O vídeo fica pronto hoje à tarde. Assim que publicar eu te mando o link por aqui.",
                "Hi Marina! The video will be ready this afternoon. I will send you the link here as soon as it is out."
            ), from: mail, age: 900, formatted: true),
            clip(64, .text, "let panel = NotchPanel(frame: frame, hiddenFromCapture: true)", from: xcode, age: 2_400),
            clip(65, .files, "/Users/ana/Desktop/roteiro.pdf\n/Users/ana/Desktop/capa.png", from: finder, age: 90_000),
        ] + pictures
    }

    /// What the sites of the links above say.
    public static var sites: [UUID: LinkPreview] {
        var guidelines = LinkPreview(
            title: "Human Interface Guidelines", summary: L("Como desenhar para cada plataforma", "How to design for each platform"), siteName: "Apple Developer"
        )
        #if canImport(CoreGraphics) && canImport(ImageIO)
        guidelines.imageURL = DemoPicture.card.file
        #endif
        return [id(61): guidelines]
    }

    /// A picture, where there is something to draw it with.
    private static var pictures: [(clip: Clip, payload: ClipPayload)] {
        #if canImport(CoreGraphics) && canImport(ImageIO)
        guard let png = DemoPicture.dusk.png else { return [] }
        let clip = Clip(
            id: id(66), kind: .image, source: Clip.Source(bundleID: "com.apple.Preview", name: L("Pré-Visualização", "Preview")),
            copiedAt: now.addingTimeInterval(-420), pixelWidth: DemoPicture.dusk.width, pixelHeight: DemoPicture.dusk.height, byteCount: png.count
        )
        return [(clip, ClipPayload(items: [.init(representations: [.init(type: "public.png", data: png)])]))]
        #else
        return []
        #endif
    }

    public static var song: NowPlaying {
        NowPlaying(
            id: "demo-song", kind: .music, title: "Night Drive", artist: "The Paper Moons", album: "City Lights",
            appID: "com.apple.Music", appName: L("Música", "Music"), duration: 214, elapsed: 83, measuredAt: now,
            isShuffled: false, repeatMode: .off, commands: [.toggle, .next, .previous, .seek, .shuffle, .repeats]
        )
    }

    public static var video: NowPlaying {
        NowPlaying(
            id: "demo-video", kind: .video, title: L("Como o notch virou interface", "How the notch became an interface"),
            artist: "Design Notes", appID: "com.apple.Safari", appName: "Safari", duration: 754, elapsed: 312, measuredAt: now,
            commands: [.toggle, .seek, .skip]
        )
    }
}

/// What is in a project is read from the repositories that hold it, as the store does.
public final class DemoProjects: ProjectsRepository {
    private let all: MutexBox<[UUID: Project]>
    private let notes: DemoNotes
    private let conversations: DemoConversations
    private let meetings: DemoMeetings
    private let broadcaster = ChangeBroadcaster<Void>()

    public init(
        _ projects: [Project], notes: DemoNotes = DemoNotes([]), conversations: DemoConversations = DemoConversations(isEmpty: true),
        meetings: DemoMeetings = DemoMeetings([])
    ) {
        all = MutexBox(Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) }))
        self.notes = notes
        self.conversations = conversations
        self.meetings = meetings
    }

    public func projects() -> [Project] {
        all.withLock { Array($0.values) }.sorted { ($0.isArchived ? 1 : 0, $0.name) < ($1.isArchived ? 1 : 0, $1.name) }
    }
    public func project(id: UUID) -> Project? { all.withLock { $0[id] } }
    public func save(_ project: Project) { all.withLock { $0[project.id] = project }; broadcaster.send(()) }
    public func delete(id: UUID) {
        for item in items(in: id, limit: .max) { put(item.id, in: nil) }
        all.withLock { $0[id] = nil }
        broadcaster.send(())
    }
    public func items(in projectID: UUID, limit: Int) -> [ProjectItem] {
        let items = notes.notes(in: projectID).map { ProjectItem(id: .note($0.id), title: $0.title, date: $0.updatedAt) }
            + conversations.conversations(in: projectID, limit: .max).map { ProjectItem(id: .conversation($0.id), title: $0.title, date: $0.updatedAt) }
            + meetings.meetings(in: projectID, limit: .max).map { ProjectItem(id: .meeting($0.id), title: $0.title, date: $0.startedAt) }
        return Array(items.sorted { $0.date > $1.date }.prefix(limit))
    }
    public func assign(_ item: ProjectItemID, to projectID: UUID?) { _ = move(item, to: projectID) }
    public func move(_ item: ProjectItemID, to projectID: UUID?) -> [ProjectItemID] {
        var items = [item]
        if case .meeting(let id) = item {
            // Its note goes with it, unless it was put in another place.
            let old = place(of: item)
            items += notes.notes(in: nil).filter { $0.meetingID == id && $0.projectID == old }.map { .note($0.id) }
        }
        for item in items { put(item, in: projectID) }
        broadcaster.send(())
        return items
    }
    public func putBack(_ items: [ProjectItemID], in projectID: UUID?, from current: UUID?) {
        for item in items where place(of: item) == current { put(item, in: projectID) }
        broadcaster.send(())
    }
    private func place(of item: ProjectItemID) -> UUID? {
        switch item {
        case .note(let id): notes.note(id: id)?.projectID
        case .conversation(let id): conversations.conversation(id: id)?.projectID
        case .meeting(let id): meetings.record(id: id)?.meeting.projectID
        }
    }
    private func put(_ item: ProjectItemID, in projectID: UUID?) {
        switch item {
        case .note(let id): notes.move(id, to: projectID)
        case .conversation(let id): conversations.move(id, to: projectID)
        case .meeting(let id): meetings.move(id, to: projectID)
        }
    }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

public final class DemoClips: ClipsRepository {
    private let items: MutexBox<[UUID: (clip: Clip, payload: ClipPayload)]>
    private let images: [UUID: URL]
    private let broadcaster = ChangeBroadcaster<Void>()

    /// - Parameter images: files for the clips that are pictures. Without one, the picture comes from the payload.
    public init(_ clips: [(clip: Clip, payload: ClipPayload)], images: [UUID: URL] = [:]) {
        items = MutexBox(Dictionary(uniqueKeysWithValues: clips.map { ($0.clip.id, $0) }))
        self.images = images
    }

    public func clips(matching query: String, kind: Clip.Kind?, limit: Int) -> [Clip] {
        let words = query.split(separator: " ")
        let found = items.withLock { $0.values.map(\.clip) }.filter { clip in
            (kind == nil || clip.kind == kind) && words.allSatisfy { word in
                [clip.text, clip.title ?? "", clip.source?.name ?? ""].contains { $0.localizedCaseInsensitiveContains(word) }
            }
        }
        return Array(found.sorted { ($0.isPinned ? 1 : 0, $0.copiedAt) > ($1.isPinned ? 1 : 0, $1.copiedAt) }.prefix(limit))
    }
    public func clip(id: UUID) -> Clip? { items.withLock { $0[id]?.clip } }
    public func kinds() -> Set<Clip.Kind> { items.withLock { Set($0.values.map(\.clip.kind)) } }
    public func save(_ clip: Clip, payload: ClipPayload) -> Clip {
        let saved = items.withLock { all in
            var clip = clip
            if let known = all.values.first(where: { $0.payload == payload })?.clip {
                clip.id = known.id
                clip.isPinned = known.isPinned
            }
            all[clip.id] = (clip, payload)
            return clip
        }
        broadcaster.send(())
        return saved
    }
    public func payload(of id: UUID) -> ClipPayload? { items.withLock { $0[id]?.payload } }
    public func imageURL(for id: UUID) -> URL? {
        if let image = images[id] { return image }
        guard let item = items.withLock({ $0[id] }), item.clip.kind == .image, let data = item.payload.items.first?.representations.first?.data
        else { return nil }
        let folder = FileManager.default.temporaryDirectory.appending(path: "nocthly-demo", directoryHint: .isDirectory)
        let url = folder.appending(path: id.uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: url)
        return url
    }
    public func setPinned(_ isPinned: Bool, id: UUID) { items.withLock { $0[id]?.clip.isPinned = isPinned }; broadcaster.send(()) }
    public func delete(id: UUID) { items.withLock { $0[id] = nil }; broadcaster.send(()) }
    public func prune(copiedBefore date: Date?, keeping limit: Int) {
        items.withLock { all in
            if let date { all = all.filter { $0.value.clip.isPinned || $0.value.clip.copiedAt >= date } }
        }
        broadcaster.send(())
    }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

/// Sites that were asked before. The others say nothing, or never answer.
public final class DemoLinkPreviews: LinkPreviewing {
    private let known: [UUID: LinkPreview]
    private let isSlow: Bool

    public init(_ known: [UUID: LinkPreview] = [:], isSlow: Bool = false) {
        self.known = known
        self.isSlow = isSlow
    }

    public func saved(for clips: [Clip]) async -> [UUID: LinkPreview] {
        clips.filter { $0.kind == .link }.reduce(into: [:]) { $0[$1.id] = known[$1.id] ?? (isSlow ? nil : LinkPreview()) }
    }
    public func preview(of clip: Clip) async -> LinkPreview? {
        while isSlow, (try? await Task.sleep(for: .seconds(3_600))) != nil {}
        return known[clip.id]
    }
}

public final class DemoClipboard: ClipboardService {
    private let current: MutexBox<ClipboardStatus>
    private let broadcaster = ChangeBroadcaster<ClipboardStatus>()
    /// What was copied again, for tests.
    public let copied = MutexBox<[(id: UUID, isPlain: Bool)]>([])

    public init(_ status: ClipboardStatus = ClipboardStatus(state: .watching)) { current = MutexBox(status) }

    public func status() -> AsyncStream<ClipboardStatus> { broadcaster.stream(startingWith: current.withLock { $0 }) }
    public func set(_ status: ClipboardStatus) {
        current.withLock { $0 = status }
        broadcaster.send(status)
    }
    public func pause(until date: Date?) { set(ClipboardStatus(state: .paused(until: date))) }
    public func resume() { set(ClipboardStatus(state: .watching)) }
    public func copy(_ id: UUID, asPlainText: Bool) { copied.withLock { $0.append((id, asPlainText)) } }
    @MainActor public func openSettings() {}
    public func alwaysLeavesOut(_ bundleID: String) -> Bool { DemoData.passwordApps.contains(bundleID) }
}

public final class DemoMedia: MediaService {
    private let current: MutexBox<NowPlaying?>
    private let source: MediaSourceState
    private let broadcaster = ChangeBroadcaster<NowPlaying?>()
    /// What was asked for, for tests.
    public let sent = MutexBox<[MediaCommand]>([])

    public init(_ playing: NowPlaying? = nil, state: MediaSourceState = .everyApp) {
        current = MutexBox(playing)
        source = state
    }

    public func nowPlaying() -> AsyncStream<NowPlaying?> { broadcaster.stream(startingWith: current.withLock { $0 }) }
    public func state() -> AsyncStream<MediaSourceState> { AsyncStream { $0.yield(source) } }
    public func set(_ playing: NowPlaying?) {
        current.withLock { $0 = playing }
        broadcaster.send(playing)
    }
    public func send(_ command: MediaCommand) {
        sent.withLock { $0.append(command) }
        guard var playing = current.withLock({ $0 }) else { return }
        let now = Date()
        playing.elapsed = playing.position(at: now)
        playing.measuredAt = now
        switch command {
        case .toggle: playing.isPlaying.toggle()
        case .play: playing.isPlaying = true
        case .pause: playing.isPlaying = false
        case .next, .previous: playing.elapsed = 0
        case .seek(let position): playing.elapsed = min(max(position, 0), playing.duration ?? .infinity)
        case .skip(let seconds): playing.elapsed = min(max(playing.elapsed + seconds, 0), playing.duration ?? .infinity)
        case .setShuffle(let isOn): playing.isShuffled = isOn
        case .setRepeat(let mode): playing.repeatMode = mode
        }
        set(playing)
    }
    public func players() -> [MediaPlayerApp] {
        [MediaPlayerApp(id: "com.apple.Music", name: L("Música", "Music")), MediaPlayerApp(id: "com.spotify.client", name: "Spotify")]
    }
    @MainActor public func openApp(_ id: String) {}
}
