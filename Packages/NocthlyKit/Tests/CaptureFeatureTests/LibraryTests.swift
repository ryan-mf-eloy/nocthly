import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDemo
@testable import NocthlyDesign
import Testing
@testable import CaptureFeature

@MainActor
@Suite struct ThumbnailStoreTests {
    private func item(_ name: String) -> CaptureItem {
        CaptureItem(kind: .screenshot, fileURL: URL(filePath: "/captures/\(name).png"), pixelWidth: 10, pixelHeight: 10)
    }

    @Test func theCountIsBoundedAndTheOldestGoesFirst() async {
        let store = ThumbnailStore(limits: .init(count: 3), decode: { _, _ in TestImage.make(4, 4) }, stamp: { _ in .distantPast })
        for name in ["a", "b", "c"] { _ = await store.image(for: item(name), side: 100) }
        #expect(store.ready(item("a"), side: 100) != nil, "looking at it makes it recent")
        _ = await store.image(for: item("d"), side: 100)
        #expect(store.count == 3)
        #expect(store.ready(item("a"), side: 100) != nil)
        #expect(store.ready(item("b"), side: 100) == nil)
    }

    @Test func thePixelsAreBoundedToo() async {
        let store = ThumbnailStore(limits: .init(cost: 100 * 100 * 4 * 2), decode: { _, _ in TestImage.make(100, 100) }, stamp: { _ in .distantPast })
        for index in 0..<6 { _ = await store.image(for: item("\(index)"), side: 100) }
        #expect(store.count == 2)
        #expect(store.cost <= 80_000)
    }

    @Test func onePictureIsMadeOnceForManyCells() async {
        let made = MutexBox(0)
        let store = ThumbnailStore(decode: { _, _ in
            made.withLock { $0 += 1 }
            try? await Task.sleep(for: .milliseconds(20))
            return TestImage.make(4, 4)
        }, stamp: { _ in .distantPast })
        let shared = item("a")
        async let first = store.image(for: shared, side: 100)
        async let second = store.image(for: shared, side: 100)
        #expect(await first != nil)
        #expect(await second != nil)
        #expect(await store.image(for: shared, side: 100) != nil)
        #expect(made.withLock { $0 } == 1)
    }

    @Test func aChangedFileIsReadAgainAndAMissingOneForgotten() async {
        let made = MutexBox(0)
        let stamp = MutexBox<Date?>(Date(timeIntervalSince1970: 1))
        let store = ThumbnailStore(decode: { _, _ in
            made.withLock { $0 += 1 }
            return TestImage.make(4, 4)
        }, stamp: { _ in stamp.withLock { $0 } })
        _ = await store.image(for: item("a"), side: 100)
        stamp.withLock { $0 = Date(timeIntervalSince1970: 2) }
        _ = await store.image(for: item("a"), side: 100)
        #expect(made.withLock { $0 } == 2)
        stamp.withLock { $0 = nil }
        #expect(await store.image(for: item("a"), side: 100) == nil)
        #expect(store.count == 0)
    }

    @Test func whatScrolledAwayIsNotMade() async {
        let made = MutexBox<[String]>([])
        let isBusy = MutexBox(true)
        let store = ThumbnailStore(limits: .init(parallel: 1), decode: { item, _ in
            made.withLock { $0.append(item.fileURL.lastPathComponent) }
            while isBusy.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(1)) }
            return TestImage.make(4, 4)
        }, stamp: { _ in .distantPast })
        let first = Task { await store.image(for: item("first"), side: 100) }
        #expect(await eventually { made.withLock { $0 } == ["first.png"] })
        // A flick through the history: cells come and go before their turn.
        let gone = MutexBox(0)
        let passing = (0..<50).map { index in
            Task {
                _ = await store.image(for: item("\(index)"), side: 100)
                gone.withLock { $0 += 1 }
            }
        }
        let staying = Task { await store.image(for: item("7"), side: 100) }
        try? await Task.sleep(for: .milliseconds(20))
        passing.forEach { $0.cancel() }
        #expect(await eventually { gone.withLock { $0 } == 49 }, "all but the one that is still wanted")
        isBusy.withLock { $0 = false }
        let last = Task { await store.image(for: item("last"), side: 100) }
        #expect(await first.value != nil)
        #expect(await staying.value != nil, "another cell still wanted this one")
        #expect(await last.value != nil)
        #expect(made.withLock { $0 } == ["first.png", "7.png", "last.png"])
        #expect(await store.image(for: item("3"), side: 100) != nil, "it can come back")
    }

    @Test func onlyAFewAreMadeAtATime() async {
        let state = MutexBox((now: 0, most: 0))
        let store = ThumbnailStore(limits: .init(parallel: 2), decode: { _, _ in
            state.withLock { $0.now += 1; $0.most = max($0.most, $0.now) }
            try? await Task.sleep(for: .milliseconds(5))
            state.withLock { $0.now -= 1 }
            return TestImage.make(4, 4)
        }, stamp: { _ in .distantPast })
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<10 {
                let item = item("\(index)")
                group.addTask { _ = await store.image(for: item, side: 100) }
            }
        }
        #expect(store.count == 10)
        #expect(state.withLock(\.most) == 2)
    }
}

@Suite struct MosaicTests {
    private let width: CGFloat = 632

    @Test(arguments: [
        [1.6, 1.78, 0.9, 2.26, 1.6, 1.33], [1.6], [1.6, 1.6, 1.6], Array(repeating: 0.9, count: 23), Array(repeating: 2.6, count: 5), [2.6, 0.9, 0.9, 2.6],
    ] as [[CGFloat]])
    func everyPictureHasAPlaceAndFullRowsReachTheEdges(ratios: [CGFloat]) {
        let rows = Mosaic.rows(ratios, width: width)
        #expect(rows.flatMap { Array($0.items) } == Array(ratios.indices))
        for row in rows {
            let total = row.widths.reduce(0, +) + Mosaic.spacing * CGFloat(row.widths.count - 1)
            #expect(row.widths.count == row.items.count)
            #expect(total <= width + 0.001)
            if row != rows.last { #expect(abs(total - width) < 0.001) }
            #expect((80...210).contains(row.height), "large enough to recognise, and never one that fills the panel")
        }
    }

    @Test func aFewPicturesKeepTheirSize() throws {
        let row = try #require(Mosaic.rows([1.6, 1.6], width: width).first)
        #expect(row.height == Mosaic.height)
        #expect(row.widths == [211, 211])
        #expect(Mosaic.rows([], width: width).isEmpty)
    }

    @Test func extremeShapesAreCut() {
        func item(_ width: Int, _ height: Int) -> CaptureItem {
            CaptureItem(kind: .screenshot, fileURL: URL(filePath: "/a.png"), pixelWidth: width, pixelHeight: height)
        }
        #expect(Mosaic.ratio(of: item(4000, 40)) == Mosaic.ratios.upperBound)
        #expect(Mosaic.ratio(of: item(100, 3000)) == Mosaic.ratios.lowerBound)
        #expect(Mosaic.ratio(of: item(0, 0)) == 1.6)
    }
}

@MainActor
@Suite struct WordFinderTests {
    private func item(_ name: String, text: String = "Fatura 2041", kind: CaptureItem.Kind = .screenshot) -> CaptureItem {
        CaptureItem(kind: kind, fileURL: URL(filePath: "/captures/\(name).png"), pixelWidth: 10, pixelHeight: 10, recognizedText: text)
    }

    private nonisolated static let box = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.05)

    @Test func theMatchIsFoundWithoutCaseOrAccents() async {
        let finder = WordFinder { _ in [FoundWord(text: "Reunião", box: Self.box), FoundWord(text: "ontem", box: .zero)] }
        #expect(await finder.places(of: "reuniao", in: item("a")) == [Self.box])
        #expect(await finder.places(of: "passaporte", in: item("a")).isEmpty)
        #expect(await finder.places(of: "  ", in: item("a")).isEmpty)
    }

    @Test func eachPictureIsReadOnceAndOneAtATime() async {
        let state = MutexBox((reads: 0, now: 0, most: 0))
        let finder = WordFinder { _ in
            state.withLock { $0.reads += 1; $0.now += 1; $0.most = max($0.most, $0.now) }
            try? await Task.sleep(for: .milliseconds(5))
            state.withLock { $0.now -= 1 }
            return [FoundWord(text: "Fatura", box: Self.box)]
        }
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<12 {
                let item = item("\(index % 3)")
                group.addTask { #expect(await finder.places(of: "fat", in: item) == [Self.box]) }
            }
        }
        #expect(state.withLock(\.reads) == 3)
        #expect(state.withLock(\.most) == 1)
    }

    @Test func videosAndPicturesWithoutTextAreNotRead() async {
        let reads = MutexBox(0)
        let finder = WordFinder { _ in
            reads.withLock { $0 += 1 }
            return []
        }
        _ = await finder.places(of: "fatura", in: item("a", text: ""))
        _ = await finder.places(of: "fatura", in: item("b", kind: .recording))
        #expect(reads.withLock { $0 } == 0)
    }
}

@MainActor
@Suite struct CaptureHistoryModelTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func item(_ name: String, day: Int, hour: Int = 12, kind: CaptureItem.Kind = .screenshot, text: String = "") -> CaptureItem {
        CaptureItem(
            kind: kind, fileURL: URL(filePath: "/captures/\(name)"), createdAt: Date(timeIntervalSince1970: TimeInterval((day * 24 + hour) * 3600)),
            pixelWidth: 10, pixelHeight: 10, duration: kind == .recording ? 5 : nil, recognizedText: text
        )
    }

    private func model(
        _ items: [CaptureItem], repository: (any CapturesRepository)? = nil, system: FakeSystem = FakeSystem(), copied: MutexBox<[URL]> = MutexBox([]),
        isInCall: Bool = false
    ) async -> (CaptureHistoryModel, DemoCaptures) {
        let captures = DemoCaptures()
        items.forEach { captures.save($0) }
        var services = AppServices.demo()
        services.captures = repository ?? captures
        services.system = system
        services.meetingControl = FakeCall(isRunning: isInCall)
        var copier = CaptureCopier(system: system, clipboard: system.makeClipboard())
        copier.copyFiles = { urls in copied.withLock { $0 = urls } }
        let model = CaptureHistoryModel(
            services: services, thumbnails: ThumbnailStore(), drafts: CaptureDrafts(), words: WordFinder { _ in [] }, copier: copier,
            calendar: Self.calendar, defaults: UserDefaults(suiteName: "capture-library-\(UUID().uuidString)") ?? .standard
        )
        await model.load()
        return (model, captures)
    }

    @Test func itemsAreGroupedByDayNewestFirst() async {
        let items = [item("a", day: 3, hour: 9), item("b", day: 3, hour: 18), item("c", day: 1)]
        let (model, _) = await model(items)
        #expect(model.phase == .loaded)
        #expect(model.days.map { $0.items.map(\.fileURL.lastPathComponent) } == [["b", "a"], ["c"]])
    }

    @Test func filterAndSearchCombine() async {
        let items = [
            item("a", day: 3, text: "Reunião com a Júlia"), item("b", day: 2, kind: .recording), item("c", day: 1, text: "Fatura da Julia, maio"),
        ]
        let (model, _) = await model(items)
        model.query = "julia"
        #expect(model.days.flatMap(\.items) == [items[0], items[2]])
        model.query = " maio JÚLIA "
        #expect(model.days.flatMap(\.items) == [items[2]])
        model.filter = .videos
        #expect(model.days.isEmpty)
        #expect(!model.items.isEmpty)
        model.query = "   "
        #expect(!model.isSearching)
        #expect(model.days.flatMap(\.items) == [items[1]])
    }

    @Test func aSearchSeesNewTextAndDays() async {
        let old = item("old.png", day: 1, text: "nada")
        let (model, captures) = await model([old, item("new.png", day: 3)])
        model.query = "fatura"
        #expect(model.days.isEmpty)
        // The words arrive after the capture.
        var read = old
        read.recognizedText = "FATURA 2041"
        captures.save(read)
        await model.load()
        #expect(model.days.flatMap(\.items) == [read])
        model.query = "fatura \(CaptureText.day(old.createdAt).split(separator: " ").last ?? "")"
        #expect(model.days.flatMap(\.items) == [read], "the day can be searched together with the text")
        model.query = "fatura new"
        #expect(model.days.isEmpty)
    }

    @Test func thousandsOfCapturesAreAllThere() async {
        let items = (0..<3000).map { item("\($0).png", day: $0 / 10, hour: $0 % 10, text: $0 == 0 ? "a mais antiga" : "") }
        let (model, _) = await model(items)
        #expect(model.items.count == 3000)
        #expect(model.days.count == 300)
        model.query = "mais antiga"
        #expect(model.days.flatMap(\.items) == [items[0]])
    }

    @Test func theArrowsFollowTheRowsOnScreen() async {
        // Six squares in the first day make rows of five and one; the second day starts another.
        let items = (0..<6).map { item("a\($0)", day: 3, hour: 20 - $0) } + [item("b0", day: 1, hour: 10), item("b1", day: 1, hour: 9)]
        let (model, _) = await model(items)
        #expect(model.days.map { $0.rows.map(\.tiles.count) } == [[5, 1], [2]])
        func name() -> String? { model.selected?.fileURL.lastPathComponent }
        model.move(.down)
        #expect(name() == "a0")
        for _ in 0..<3 { model.move(.right) }
        #expect(name() == "a3")
        model.move(.down)
        #expect(name() == "a5", "the closest one below")
        model.move(.left)
        #expect(name() == "a4")
        model.move(.right)
        model.move(.down)
        #expect(name() == "b0")
        model.move(.down)
        model.move(.right)
        model.move(.right)
        #expect(name() == "b1", "nothing comes after")
        model.move(.up)
        model.move(.up)
        #expect(name() == "a0")
    }

    @Test func severalAreChosenAndCopiedInTheOrderOfTheScreen() async throws {
        let folder = TemporaryFolder()
        let shots = try (0..<4).map { index in
            var item = try folder.screenshot()
            item.createdAt = Date(timeIntervalSince1970: TimeInterval(100_000 - index))
            return item
        }
        let copied = MutexBox<[URL]>([])
        let (model, _) = await model(shots, copied: copied)
        model.pick(shots[3].id)
        model.pick(shots[1].id)
        #expect(model.isPicking)
        model.pick(shots[3].id)
        #expect(model.pickedItems == [shots[1]])
        model.pick(shots[1].id)
        #expect(!model.isPicking)

        model.pick(shots[2].id)
        model.pick(through: shots[0].id)
        #expect(model.pickedItems == Array(shots[0...2]), "Shift takes everything in between")
        await model.copyPicked()
        #expect(copied.withLock { $0 } == shots[0...2].map(\.fileURL))
        #expect(!model.isPicking, "it is done")
        #expect(model.toast != nil)
    }

    @Test func theChoiceForgetsWhatASearchHides() async {
        let items = [item("a", day: 3), item("b", day: 2, kind: .recording)]
        let (model, _) = await model(items)
        model.pickAll()
        #expect(model.picked.count == 2)
        model.filter = .videos
        #expect(model.pickedItems == [items[1]])
        model.filter = .all
        #expect(model.picked.count == 1, "nothing hidden is deleted later by surprise")
    }

    @Test func severalAreSavedElsewhereWithoutReplacingAnything() async throws {
        let (folder, target) = (TemporaryFolder(), TemporaryFolder())
        let shots = [try folder.screenshot(), try folder.screenshot()]
        let system = FakeSystem()
        system.folder = target.url
        let (model, _) = await model(shots, system: system)
        for _ in 0..<2 {
            model.pickAll()
            await model.savePicked()
        }
        #expect(!model.isPicking)
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.url.path(percentEncoded: false)).count == 4)
        #expect(shots.allSatisfy { CaptureStore.exists($0.fileURL) })
        model.toast?.action?()
        #expect(system.revealed.count == 1)
    }

    @Test func theWindowOfMacOSAsksFirstDuringACall() async throws {
        let (folder, target) = (TemporaryFolder(), TemporaryFolder())
        let shot = try folder.screenshot()
        let system = FakeSystem()
        system.folder = target.url
        let (model, _) = await model([shot], system: system, isInCall: true)
        model.pick(shot.id)
        await model.savePicked()
        #expect(model.isAskingToPickFolder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.url.path(percentEncoded: false)).isEmpty)
        await model.pickFolder()
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.url.path(percentEncoded: false)).count == 1)
    }

    @Test func severalAreDeletedAtOnce() async {
        let items = [item("a", day: 3), item("b", day: 2), item("c", day: 1)]
        let (model, captures) = await model(items)
        model.pick(items[0].id)
        model.pick(items[2].id)
        model.deleting = model.pickedItems
        #expect(model.isAskingToDelete)
        await model.deleteFiles(of: model.deleting)
        #expect(captures.captures(limit: 9) == [items[1]])
        #expect(!model.isPicking)
    }

    @Test func removingCanBeUndoneAndSelectsTheNext() async throws {
        let items = [item("a", day: 3), item("b", day: 2), item("c", day: 1)]
        let (model, captures) = await model(items)
        model.selectedID = items[1].id
        await model.remove(items[1])
        #expect(captures.captures(limit: 9).count == 2)
        #expect(model.selectedID == items[2].id)
        let undo = try #require(model.toast?.action)
        undo()
        #expect(await eventually { captures.captures(limit: 9).count == 3 })
    }

    @Test func whatLeavesTheListLeavesNoDraftBehind() async throws {
        let shot = item("a", day: 3)
        let (model, captures) = await model([shot])
        var draft = CaptureDrafts.Draft(document: AnnotationDocument(baseSize: CGSize(width: 10, height: 10)), onDisk: EditorContent())
        draft.onDisk.crop = CGRect(x: 0, y: 0, width: 5, height: 5)
        model.drafts.keep(draft, for: shot.id)
        await model.remove(shot)
        #expect(!model.drafts.contains(shot.id), "quitting would ask about a capture that cannot be opened")
        let undo = try #require(model.toast?.action)
        undo()
        #expect(await eventually { captures.captures(limit: 9).count == 1 })
        #expect(model.drafts[shot.id]?.onDisk == draft.onDisk)
    }

    @Test func itFollowsTheRepository() async {
        let (model, captures) = await model([])
        let task = Task { await model.follow() }
        defer { task.cancel() }
        #expect(await eventually { model.revision >= 2 })
        captures.save(item("a", day: 3))
        #expect(await eventually { model.items.count == 1 })
    }

    @Test func aFailureOffersToTryAgain() async {
        let (model, _) = await model([], repository: FailingCaptures())
        guard case .failed(let message) = model.phase else {
            Issue.record("expected a failure")
            return
        }
        #expect(!message.isEmpty)
    }

    @Test func aMissingFileIsExplained() async {
        let system = FakeSystem()
        let items = [item("gone.png", day: 1)]
        let (model, _) = await model(items, system: system)
        model.reveal(items[0])
        #expect(system.revealed.isEmpty)
        #expect(model.toast != nil)
        model.toast = nil
        await model.copy(items[0])
        #expect(model.toast != nil)
        #expect(system.images.isEmpty)
    }

    @Test func theSelectionLeavesWithWhatTheFilterHides() async {
        let items = [item("a", day: 3), item("b", day: 2, kind: .recording)]
        let (model, _) = await model(items)
        model.selectedID = items[0].id
        model.filter = .videos
        #expect(model.selectedID == nil)
    }
}
