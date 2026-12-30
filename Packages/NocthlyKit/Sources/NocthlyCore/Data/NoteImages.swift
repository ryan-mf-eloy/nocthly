import Foundation

/// Images pasted into notes. A note refers to them with a path relative to the app's data folder.
public protocol NoteImageStoring: Sendable {
    /// Saves the image and returns the path to use in Markdown, e.g. "Attachments/6F9619FF-….png".
    func save(_ image: ImageAttachment) throws -> String
    /// The file behind a path used in a note. `nil` for anything outside the attachments folder.
    func url(for path: String) -> URL?
}
