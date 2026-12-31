import Synchronization

struct CaptureFormat: Hashable, Sendable {
    var sampleRate: Double
    /// The raw channels of a microphone array, far below the usual level.
    var isRawArray = false
}

/// Carries mono audio from a capture callback to a worker.
///
/// `@unchecked Sendable` because the callback runs on a real-time thread, where waiting for a lock or for the
/// allocator drops audio. It is safe with one writer and one reader: a slot belongs to the writer until `written`
/// moves past it and to the reader until `consumed` does, and both counters are published with release and read
/// with acquire ordering. `isWriting` turns away a callback of a device being replaced that overlaps the next one's.
final class SampleRing: @unchecked Sendable {
    struct Block: Equatable, Sendable {
        var samples: [Float]
        var format: CaptureFormat
        /// Host time of the first frame of the callback this block came from.
        var hostTime: UInt64
        /// Frames between that first frame and `samples[0]`.
        var offset: Int
    }

    private struct Header {
        var format = CaptureFormat(sampleRate: 0)
        var hostTime: UInt64 = 0
        var offset = 0
        var frames = 0
    }

    private let slotFrames: Int
    private let slotCount: Int
    private let samples: UnsafeMutablePointer<Float>
    private let headers: UnsafeMutablePointer<Header>
    private let delivered = Atomic<Int>(0)
    private let written = Atomic<Int>(0)
    private let consumed = Atomic<Int>(0)
    private let isWriting = Atomic<Bool>(false)
    private let heard = Atomic<Bool>(false)

    /// Callbacks that brought audio, silent or not.
    var deliveries: Int { delivered.load(ordering: .relaxed) }
    /// Whether anything but zeros ever arrived.
    var hasSound: Bool { heard.load(ordering: .relaxed) }

    /// The default holds between two and five seconds of a 48 kHz device; the worker empties it many times a second.
    init(slotFrames: Int = 1_024, slotCount: Int = 256) {
        self.slotFrames = slotFrames
        self.slotCount = slotCount
        samples = .allocate(capacity: slotFrames * slotCount)
        samples.initialize(repeating: 0, count: slotFrames * slotCount)
        headers = .allocate(capacity: slotCount)
        headers.initialize(repeating: Header(), count: slotCount)
    }

    deinit {
        samples.deallocate()
        headers.deallocate()
    }

    /// Real-time safe. `copy` writes the mono frames of the range to the pointer it gets.
    /// Audio that does not fit is dropped; the timeline later fills its place with silence.
    func write(
        frames: Int, format: CaptureFormat, hostTime: UInt64, copy: (UnsafeMutablePointer<Float>, Range<Int>) -> Void
    ) {
        guard !isWriting.exchange(true, ordering: .acquiring) else { return }
        defer { isWriting.store(false, ordering: .releasing) }
        delivered.add(1, ordering: .relaxed)
        var isSilent = !hasSound
        var offset = 0
        while offset < frames {
            let position = written.load(ordering: .relaxed)
            guard position - consumed.load(ordering: .acquiring) < slotCount else { return }
            let slot = position % slotCount
            let count = min(slotFrames, frames - offset)
            let output = samples + slot * slotFrames
            copy(output, offset..<offset + count)
            if isSilent, UnsafeBufferPointer(start: output, count: count).contains(where: { $0 != 0 }) {
                isSilent = false
                heard.store(true, ordering: .relaxed)
            }
            headers[slot] = Header(format: format, hostTime: hostTime, offset: offset, frames: count)
            written.store(position + 1, ordering: .releasing)
            offset += count
        }
    }

    func read() -> [Block] {
        var position = consumed.load(ordering: .relaxed)
        let end = written.load(ordering: .acquiring)
        var blocks: [Block] = []
        blocks.reserveCapacity(end - position)
        while position < end {
            let slot = position % slotCount
            let header = headers[slot]
            let start = samples + slot * slotFrames
            blocks.append(Block(
                samples: Array(UnsafeBufferPointer(start: start, count: header.frames)),
                format: header.format, hostTime: header.hostTime, offset: header.offset
            ))
            position += 1
            consumed.store(position, ordering: .releasing)
        }
        return blocks
    }
}
