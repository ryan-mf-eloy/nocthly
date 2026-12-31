import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Hands over what comes out of a pipe, and closes it at the end. Neither the readers of Foundation nor those of Dispatch
/// serve here: on Linux they miss the end of a pipe, or crash at it. This one is a thread that sleeps until something comes.
final class PipeReader: Sendable {
    /// Closing it wakes the thread.
    private let alarm = Pipe()

    /// - Parameter deliver: What came, and `nil` once at the end or after `cancel()`.
    init(_ pipe: Pipe, deliver: @escaping @Sendable (Data?) -> Void) {
        let input = pipe.fileHandleForReading, alarm = alarm.fileHandleForReading
        let thread = Thread {
            var watched = [input, alarm].map { pollfd(fd: $0.fileDescriptor, events: Int16(POLLIN), revents: 0) }
            var buffer = [UInt8](repeating: 0, count: 64 << 10)
            while true {
                if poll(&watched, 2, -1) < 0 {
                    if errno == EINTR { continue }
                    break
                }
                if watched[1].revents != 0 { break }
                let count = read(watched[0].fd, &buffer, buffer.count)
                if count > 0 {
                    deliver(Data(buffer[..<count]))
                } else if count == 0 || errno != EINTR {
                    break
                }
            }
            try? input.close()
            deliver(nil)
        }
        thread.name = "app.nocthly.media.pipe"
        thread.start()
    }

    deinit { cancel() }

    func cancel() { try? alarm.fileHandleForWriting.close() }
}
