import Foundation
import NocthlyCore
import NocthlyDemo
@testable import SettingsFeature
import Testing

@MainActor
@Suite("Keeping and taking away")
struct KeepingTests {
    private func meeting(endedDaysAgo days: Double?) -> MeetingRecord {
        let end = days.map { Date(timeIntervalSinceNow: -$0 * 86_400) }
        var meeting = DemoData.pastMeeting
        meeting.id = UUID()
        meeting.endedAt = end
        return MeetingRecord(meeting: meeting)
    }

    @Test func aShorterTimeAsksBeforeErasingMeetings() async {
        let stored = DemoMeetings([meeting(endedDaysAgo: 2), meeting(endedDaysAgo: 40), meeting(endedDaysAgo: 100), meeting(endedDaysAgo: nil)])
        let model = makeModel { $0.meetings = stored }
        await model.keepMeetings(for: 30)
        #expect(model.shortening == MeetingShortening(days: 30, count: 2), "the one going on is not counted")
        #expect(model.settings.settings.meetings.keepsDays == 0)
        model.isShortening = false
        await model.keepMeetings(for: 365)
        #expect(model.shortening == nil)
        #expect(model.settings.settings.meetings.keepsDays == 365)
        await model.keepMeetings(for: 90)
        #expect(model.shortening?.count == 1)
        model.isShortening = false
        await model.keepMeetings(for: 0)
        #expect(model.settings.settings.meetings.keepsDays == 0)
    }

    private struct Exporter: DataExporting {
        struct Full: Error {}
        let folders = MutexBox<[URL]>([])
        var fails = false
        func export(to folder: URL) throws -> URL {
            if fails { throw Full() }
            folders.withLock { $0.append(folder) }
            return folder.appending(path: "Nocthly")
        }
    }

    @Test func everythingGoesToTheChosenFolder() async {
        let system = FakeSystem(), exporter = Exporter(), folder = URL(filePath: "/tmp/there", directoryHint: .isDirectory)
        system.folder = folder
        let model = makeModel {
            $0.system = system
            $0.exporter = exporter
        }
        model.pickFolder(for: .export)
        await settle { model.toast != nil }
        #expect(exporter.folders.withLock { $0 } == [folder])
        #expect(!model.isExporting)
        #expect(model.settings.settings.storage.folder == nil, "it is not where things are kept")
    }

    @Test func aFailedExportIsTold() async {
        let model = makeModel { $0.exporter = Exporter(fails: true) }
        await model.export(to: URL(filePath: "/tmp/there"))
        #expect(model.toast != nil)
        #expect(!model.isExporting)
    }
}
