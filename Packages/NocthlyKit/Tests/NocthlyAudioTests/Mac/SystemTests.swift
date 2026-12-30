import CoreAudio
import CoreGraphics
import Foundation
import ImageIO
import NocthlyCore
import Testing
@testable import NocthlyAudio

struct PNGPixelsTests {
    /// Dark on the left, white on the right, with a black bottom half.
    private func image() throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: 80, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 40))
        context.setFillColor(gray: 1, alpha: 1)
        // Core Graphics counts from the bottom, so this is the top right quarter.
        context.fill(CGRect(x: 40, y: 20, width: 40, height: 20))
        let data = NSMutableData()
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func scalesToGreyRowsFromTheTop() throws {
        let pixels = try #require(PNGPixels.grayscale(image(), width: 4, height: 4))
        #expect(pixels.count == 16)
        #expect(pixels[0] < 40)
        #expect(pixels[3] > 215)
        #expect(pixels[12] < 40)
        #expect(pixels[15] < 40)
    }

    @Test func rejectsWhatIsNotAnImage() {
        #expect(PNGPixels.grayscale(Data("nothing".utf8), width: 4, height: 4) == nil)
        #expect(PNGPixels.grayscale(Data(), width: 4, height: 4) == nil)
        #expect(PNGPixels.grayscale(Data([1]), width: 0, height: 4) == nil)
    }
}

/// These read the real audio system, which may have no devices at all on a build machine.
@Suite(.timeLimit(.minutes(1)))
struct AudioSystemTests {
    @Test func processesHaveIdentities() {
        var reader = ProcessReader()
        let processes = reader.read()
        #expect(processes.allSatisfy { $0.pid > 0 && $0.id != 0 })
        #expect(Set(processes.map(\.id)).count == processes.count)
    }

    @Test func missingPropertiesAreNil() {
        let nothing = AudioObject(id: AudioObjectID(kAudioObjectUnknown))
        #expect(nothing.string(kAudioDevicePropertyDeviceUID) == nil)
        #expect(nothing.objects(kAudioHardwarePropertyProcessObjectList).isEmpty)
        #expect(nothing.sampleRate == 0)
        #expect(!nothing.isAlive)
    }

    @Test func listenersComeAndGo() {
        for _ in 0..<20 {
            let listener = PropertyListener(.system, kAudioHardwarePropertyDefaultOutputDevice) {}
            withExtendedLifetime(listener) {}
        }
    }

    @Test func detectorStopsWithItsListener() async {
        let task = Task {
            for await _ in MeetingDetector().meetings() {}
        }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        await task.value
    }
}
