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

    private func model(_ items: [CaptureItem], repository: (any CapturesRepository)? = nil, system: FakeSystem = FakeSystem()) async -> (CaptureHistoryModel, DemoCaptures) {
        let captures = DemoCaptures()
        items.forEach { captures.save($0) }
        var services = AppServices.demo()
        services.captures = repository ?? captures
        services.system = system
        let model = CaptureHistoryModel(services: services, thumbnails: ThumbnailStore(), drafts: CaptureDrafts(), calendar: Self.calendar)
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
        // Six in the first day make rows of four and two; the second day starts another.
        let items = (0..<6).map { item("a\($0)", day: 3, hour: 20 - $0) } + [item("b0", day: 1, hour: 10), item("b1", day: 1, hour: 9)]
        let (model, _) = await model(items)
        func name() -> String? { model.selected?.fileURL.lastPathComponent }
        model.move(.down)
        #expect(name() == "a0")
        model.move(.right)
        model.move(.right)
        model.move(.right)
        #expect(name() == "a3")
        model.move(.right)
        #expect(name() == "a4")
        model.move(.left)
        model.move(.down)
        #expect(name() == "a5", "the shorter row ends before")
        model.move(.down)
        #expect(name() == "b1")
        model.move(.down)
        model.move(.right)
        #expect(name() == "b1")
        model.move(.up)
        model.move(.up)
        #expect(name() == "a1")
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
