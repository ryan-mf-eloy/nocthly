/// Which channels of a device make the mono track. Real-time safe.
///
/// Done by hand because `AVAudioConverter` silently writes silence when it mixes down most microphone layouts.
enum ChannelMix: Equatable, Sendable {
    /// More than two microphone channels are the raw elements of an array: adding them up would cancel speech out.
    case first
    case average

    static func microphone(channels: Int) -> ChannelMix { channels == 2 ? .average : .first }

    /// - Parameter channel: base address of each channel's samples, `stride` apart. A missing channel is silent.
    func copy(
        _ range: Range<Int>, channels: Int, stride: Int, to output: UnsafeMutablePointer<Float>,
        channel: (Int) -> UnsafePointer<Float>?
    ) {
        output.update(repeating: 0, count: range.count)
        if let first = channel(0) {
            for (index, frame) in range.enumerated() { output[index] = first[frame * stride] }
        }
        guard self == .average, channels > 1 else { return }
        for number in 1..<channels {
            guard let samples = channel(number) else { continue }
            for (index, frame) in range.enumerated() { output[index] += samples[frame * stride] }
        }
        let scale = 1 / Float(channels)
        for index in 0..<range.count { output[index] *= scale }
    }
}
