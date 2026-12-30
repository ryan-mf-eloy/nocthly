import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Hands over what arrives in a pipe, as it arrives, and closes the pipe when nobody watches it any more.
///
/// It is a thread asleep in `poll`, not a Dispatch source or `readabilityHandler`. On Linux, Dispatch misses the end
/// of a pipe and can crash when a pipe hangs up while its source is being cancelled.
final class PipeReader: Sendable {
    /// Closing it wakes the thread.
    private let alarm = Pipe()

    /// `onEnd` runs once, at the end of the data or after `cancel()`. Both closures run on the reader's thread.
    init(_ pipe: Pipe, onData: @escaping @Sendable (Data) -> Void, onEnd: @escaping @Sendable () -> Void = {}) {
        let input = pipe.fileHandleForReading
        let alarm = alarm.fileHandleForReading
        let thread = Thread {
            var watched = [input, alarm].map { pollfd(fd: $0.fileDescriptor, events: Int16(POLLIN), revents: 0) }
            var buffer = [UInt8](repeating: 0, count: 16 * 1024)
            while true {
                if poll(&watched, 2, -1) < 0 {
                    if errno == EINTR { continue }
                    break
                }
                if watched[1].revents != 0 { break }
                let count = read(watched[0].fd, &buffer, buffer.count)
                if count > 0 {
                    onData(Data(buffer[..<count]))
                } else if count == 0 || errno != EINTR {
                    break
                }
            }
            try? input.close()
            onEnd()
        }
        thread.name = "app.nocthly.pipe"
        thread.start()
    }

    deinit { cancel() }

    func cancel() { try? alarm.fileHandleForWriting.close() }
}
