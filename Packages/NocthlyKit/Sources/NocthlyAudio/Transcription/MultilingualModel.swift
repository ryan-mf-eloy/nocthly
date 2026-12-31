import Foundation
import NocthlyCore

/// The model behind the multilingual engine, for the screen that offers the download.
public enum MultilingualModel {
    public static let name = "NVIDIA Nemotron 3.5 ASR + Nemotron 3 Diarization"
    public static let license = "OpenMDW-1.1"
    /// Bytes fetched on first use: 665 MB to recognise speech and 199 MB to tell speakers apart.
    public static let downloadSize: Int64 = 864_000_000

    public static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: marker.path(percentEncoded: false))
    }

    /// Frees the disk space. The next meeting that needs the model downloads it again.
    public static func remove() throws {
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
        try FileManager.default.removeItem(at: folder)
    }

    static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Nocthly/Models/Multilingual", directoryHint: .isDirectory)
    }

    /// Written once everything loaded: a folder with files may be half a download. Every step length is a model of its own.
    private static var marker: URL {
        folder.appending(path: "ready-\(MultilingualTranscriber.step)", directoryHint: .notDirectory)
    }

    /// - Parameter recognizer: the folder of the recogniser in use. What earlier versions of the app used lies beside it.
    static func markInstalled(recognizer: URL) throws {
        guard !isInstalled else { return }
        try Data().write(to: marker)
        let files = FileManager.default
        let siblings = try? files.contentsOfDirectory(at: recognizer.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        for folder in siblings ?? [] where folder.lastPathComponent != recognizer.lastPathComponent && folder.lastPathComponent.hasSuffix("ms") {
            try? files.removeItem(at: folder)
        }
        try? files.removeItem(at: self.folder.appending(path: "ready", directoryHint: .notDirectory))
    }
}
