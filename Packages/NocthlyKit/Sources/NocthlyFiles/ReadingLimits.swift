/// What a file may cost to read. A hostile one ends at these numbers instead of taking the Mac along.
enum ReadingLimits {
    /// Of a file on the disk. Recordings are only read a piece at a time.
    static let document = 100_000_000
    static let recording = 2_000_000_000
    /// Of a plain text, which is read from its start.
    static let text = 8_000_000
    /// Of one part of an Office file, once opened, and of all of them.
    static let part = 80_000_000
    static let parts = 300_000_000
    /// Characters of a result. More than any model takes.
    static let characters = 2_000_000
    /// Pictures in a result: pages without text, frames of a video.
    static let pictures = 8
    /// Pages without text that are looked at, which takes about a second each.
    static let picturePages = 80
    static let time = Duration.seconds(90)
    /// Recordings: what is listened to, and for how long at most.
    static let listened = 3.0 * 3600
    static let listeningTime = Duration.seconds(20 * 60)
}
