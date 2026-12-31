import CoreAudio
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAudio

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
