// Connects the standard streams of the program that started it to the Nocthly app.
//
// The user's command-line apps start it as a tool server. It proves who sent it with a one-time token, then copies
// bytes both ways without looking at them, and ends when either side closes.

import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

func fail(_ message: String, status: Int32) -> Never {
    FileHandle.standardError.write(Data("nocthly-bridge: \(message)\n".utf8))
    exit(status)
}

func waitUntilReady(_ descriptor: Int32, _ events: Int32) {
    var request = pollfd(fd: descriptor, events: Int16(events), revents: 0)
    while poll(&request, 1, -1) < 0, errno == EINTR {}
}

/// False when the other end is gone.
func writeAll(_ bytes: UnsafeRawBufferPointer, to descriptor: Int32) -> Bool {
    var sent = 0
    while sent < bytes.count, let base = bytes.baseAddress {
        let count = write(descriptor, base + sent, bytes.count - sent)
        if count >= 0 { sent += count }
        else if errno == EAGAIN { waitUntilReady(descriptor, Int32(POLLOUT)) }
        else if errno != EINTR { return false }
    }
    return true
}

/// Copies until the input ends or the output is gone.
func copy(from input: Int32, to output: Int32) {
    let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 64 << 10, alignment: 16)
    defer { buffer.deallocate() }
    while true {
        let count = read(input, buffer.baseAddress, buffer.count)
        if count > 0 {
            guard writeAll(UnsafeRawBufferPointer(rebasing: buffer[..<count]), to: output) else { return }
        } else if count == 0 {
            return
        } else if errno == EAGAIN {
            waitUntilReady(input, Int32(POLLIN))
        } else if errno != EINTR {
            return
        }
    }
}

func connectToApp(_ path: String) -> Int32? {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let capacity = MemoryLayout.size(ofValue: address.sun_path)
    guard path.utf8.count < capacity else { return nil }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    #if canImport(Darwin)
    let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
    #else
    let descriptor = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
    #endif
    guard descriptor >= 0 else { return nil }
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    let result = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, size) }
    }
    guard result == 0 else {
        close(descriptor)
        return nil
    }
    return descriptor
}

signal(SIGPIPE, SIG_IGN)
let environment = ProcessInfo.processInfo.environment
guard let path = environment["NOCTHLY_BRIDGE_SOCKET"], let token = environment["NOCTHLY_BRIDGE_TOKEN"] else {
    fail("this program is started by Nocthly, through a command-line app", status: 64)
}
guard let connection = connectToApp(path) else { fail("Nocthly is not running", status: 69) }
guard Array("\(token)\n".utf8).withUnsafeBytes({ writeAll($0, to: connection) }) else {
    fail("Nocthly closed the connection", status: 69)
}

let descriptor = connection
Thread.detachNewThread {
    copy(from: descriptor, to: STDOUT_FILENO)
    exit(0)
}
copy(from: STDIN_FILENO, to: connection)
exit(0)
