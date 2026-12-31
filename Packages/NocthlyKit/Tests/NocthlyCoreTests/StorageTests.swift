import Foundation
import NocthlyCore
import Testing

@Suite struct StorageTests {
    private let drive = URL(fileURLWithPath: "/drive/Nocthly", isDirectory: true)

    @Test func everythingGoesToOneFolderUntilAnAreaHasItsOwn() {
        var settings = AppSettings()
        settings.storage.folder = drive
        func folder(_ area: StorageArea) -> String? { settings.folder(for: area, exists: { _ in false })?.path }

        #expect(folder(.meetings)?.hasPrefix("/drive/Nocthly/") == true)
        #expect(folder(.captures)?.hasPrefix("/drive/Nocthly/") == true)
        #expect(folder(.captures) != folder(.meetings))
        #expect(folder(.notes) == nil)

        settings.storage.keepsNotes = true
        #expect(folder(.notes)?.hasPrefix("/drive/Nocthly/") == true)
        settings.notes.mirrorFolder = URL(fileURLWithPath: "/vault", isDirectory: true)
        settings.capture.folder = URL(fileURLWithPath: "/shots", isDirectory: true)
        settings.storage.keepsMeetings = false
        #expect(folder(.notes) == "/vault")
        #expect(folder(.captures) == "/shots")
        #expect(folder(.meetings) == nil)
    }

    @Test func aFolderMadeInAnotherLanguageIsKept() {
        var settings = AppSettings()
        settings.storage.folder = drive
        for name in StorageArea.meetings.folderNames {
            #expect(settings.folder(for: .meetings, exists: { $0.lastPathComponent == name })?.lastPathComponent == name)
        }
    }

    @Test func settingsSavedBeforeStorageStillOpen() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"meetings":{}}"#.utf8))
        #expect(settings.storage.folder == nil)
        #expect(settings.storage.keepsMeetings)
        #expect(settings.meetings.capturesSharedScreen)
    }

    @Test func theMarkOfADriveIsFoundWithItsAccount() {
        let work = StorageLocation(id: "google-drive:work", name: "Google Drive", account: "work", root: drive)
        #expect(work.service == "google-drive")
        #expect(StorageLocation(id: StorageLocation.macID, name: "Mac", root: drive).service == nil)
        #expect(!StorageLocation(id: "box", name: "Box", root: nil).isInstalled)
    }
}
