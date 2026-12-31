import AudioToolbox
import AVFAudio
import Foundation
import NocthlyCore

/// Writes one source as mono AAC. The file starts with the meeting, so its times match the transcript's.
final class AudioFileWriter {
    private let file: AVAudioFile
    private let converter: SampleConverter
    private var isStarted = false

    /// Never replaces a file: a meeting that is resumed gets another one.
    init(source: String, folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let taken = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)))
        let url = folder.appending(path: AudioFileName.next(for: source, taken: taken), directoryHint: .notDirectory)
        file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: StreamTimeline.sampleRate,
                AVNumberOfChannelsKey: 1,
            ],
            commonFormat: .pcmFormatFloat32, interleaved: false
        )
        guard let converter = SampleConverter(from: StreamTimeline.sampleRate) else {
            throw CocoaError(.fileWriteUnknown)
        }
        self.converter = converter
    }

    func write(_ chunk: AudioChunk) throws {
        if !isStarted {
            isStarted = true
            try writeSilence(Int(chunk.start * StreamTimeline.sampleRate))
        }
        try write(chunk.samples)
    }

    func close() { file.close() }

    private func writeSilence(_ count: Int) throws {
        let second = [Float](repeating: 0, count: Int(StreamTimeline.sampleRate))
        for start in stride(from: 0, to: count, by: second.count) {
            try write(Array(second.prefix(count - start)))
        }
    }

    private func write(_ samples: [Float]) throws {
        guard !samples.isEmpty else { return }
        guard let buffer = converter.buffer(samples) else { throw CocoaError(.fileWriteUnknown) }
        try file.write(from: buffer)
    }
}
