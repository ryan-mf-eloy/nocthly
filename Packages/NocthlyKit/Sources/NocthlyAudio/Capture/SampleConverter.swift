import AVFAudio

/// Converts a mono stream from one sample rate and format to another, call after call without clicks in between.
final class SampleConverter {
    private let input: AVAudioFormat
    private let output: AVAudioFormat
    private let converter: AVAudioConverter?

    init?(from sampleRate: Double, to output: AVAudioFormat) {
        guard let input = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false
        ) else { return nil }
        self.input = input
        self.output = output
        if input == output {
            converter = nil
        } else {
            guard let converter = AVAudioConverter(from: input, to: output) else { return nil }
            self.converter = converter
        }
    }

    /// To the module's own format, 32-bit float at 16 kHz.
    convenience init?(from sampleRate: Double) {
        guard let output = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: StreamTimeline.sampleRate, channels: 1, interleaved: false
        ) else { return nil }
        self.init(from: sampleRate, to: output)
    }

    func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let source = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(max(samples.count, 1))),
              let channel = source.floatChannelData?[0]
        else { return nil }
        samples.withUnsafeBufferPointer { pointer in
            if let base = pointer.baseAddress { channel.update(from: base, count: pointer.count) }
        }
        source.frameLength = AVAudioFrameCount(samples.count)
        guard let converter else { return source }

        let capacity = Double(samples.count) * output.sampleRate / input.sampleRate
        guard let result = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(capacity) + 256) else {
            return nil
        }
        // The converter calls the block on this thread before it returns, which its type does not say.
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = source
        var error: NSError?
        let status = converter.convert(to: result, error: &error) { _, status in
            guard let next = pending else {
                status.pointee = .noDataNow
                return nil
            }
            pending = nil
            status.pointee = .haveData
            return next
        }
        return status == .error ? nil : result
    }

    func samples(_ samples: [Float]) -> [Float] {
        guard converter != nil else { return samples }
        guard let result = buffer(samples), let channel = result.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(result.frameLength)))
    }
}
