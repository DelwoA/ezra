import Foundation
import Testing

@testable import EzraFormatting

@Suite struct KeyboardTestReportTests {
    private func report(_ change: (inout KeyboardTestReport.Recording) -> Void) -> KeyboardTestReport {
        var recording = KeyboardTestReport.Recording(permission: .granted)
        recording.category = .done
        recording.activation = .done
        recording.engine = .done
        recording.buffers = 15
        recording.peak = 0.25
        recording.memory = .init(used: 20 << 20, left: 40 << 20)
        change(&recording)
        return KeyboardTestReport(
            recording: recording, memory: .init(used: 15_204_352, left: 45 << 20),
            highestMemory: 31 << 20, isAppSessionLive: false, device: "iPhone13,2", system: "27.3")
    }

    /// Catches a line that is missing, in the wrong place or in the wrong unit. The text is all that we get back.
    @Test func aRecordingThatWorksIsReportedInFull() {
        let report = report { _ in }
        #expect(report.verdict == .records)
        #expect(
            report.text == """
                Keyboard test: The keyboard can record by itself.
                Microphone permission: allowed
                Audio session set up: yes
                Audio session active: yes
                Recording started: yes
                Audio buffers: 15
                Loudest sample (0 to 1): 0.2500
                App's microphone session: off
                Memory before: 14.5 MB used, 45.0 MB left
                Memory while recording: 20.0 MB used, 40.0 MB left
                Highest memory before the test: 31.0 MB
                iPhone13,2, iOS 27.3
                """)
    }

    /// Catches zeros that iOS delivers without permission being reported as a fault of the microphone.
    @Test func withoutPermissionThatIsTheResult() {
        let report = report {
            $0.permission = .denied
            $0.peak = 0
        }
        #expect(report.verdict == .noPermission)
        #expect(report.text.contains("Microphone permission: not allowed"))
    }

    /// Catches a wrong "no": the permission a keyboard sees may not match what it can do.
    @Test func soundCountsMoreThanTheReportedPermission() {
        #expect(report { $0.permission = .notAsked }.verdict == .records)
    }

    /// Catches a lost error code, and later steps that look as if they had failed too.
    @Test func aRefusedSessionNamesTheErrorAndStopsThere() {
        let report = report {
            $0.activation = .failed(NSError(domain: NSOSStatusErrorDomain, code: 561_145_187))
            $0.engine = .notReached
            $0.buffers = 0
            $0.peak = 0
            $0.memory = nil
        }
        #expect(report.verdict == .refused)
        #expect(report.text.contains("Audio session active: no (NSOSStatusErrorDomain 561145187)"))
        #expect(report.text.contains("Recording started: not tried"))
        #expect(report.text.contains("Memory while recording: not measured"))
    }

    /// Catches "it works" for an engine that starts and then delivers nothing.
    @Test func anEngineWithoutBuffersIsNoRecording() {
        let report = report {
            $0.buffers = 0
            $0.peak = 0
        }
        #expect(report.verdict == .noAudio)
    }

    /// Catches "it works" for buffers that hold only zeros, or noise too faint to be a microphone.
    @Test(arguments: [0, 0.00009] as [Float])
    func silentBuffersAreNoRecording(peak: Float) {
        #expect(report { $0.peak = peak }.verdict == .onlySilence)
    }

    /// Catches "0.0 MB left", which would read as a keyboard about to be ended.
    @Test func memoryThatIOSDoesNotReportIsUnknown() {
        let report = report { $0.memory = .init(used: nil, left: 0) }
        #expect(report.text.contains("Memory while recording: unknown used, unknown left"))
    }
}

@Suite struct ProcessMemoryTests {
    /// Catches another field of the same record, and a value that forgets the peak once the memory is free again.
    @Test func theHighestMemoryStaysAfterItIsFree() throws {
        let before = try #require(ProcessMemory.current.used)
        let size = 64 << 20
        let block = UnsafeMutableRawBufferPointer.allocate(byteCount: size, alignment: 16_384)
        // iOS counts memory only once it is used.
        _ = block.initializeMemory(as: UInt8.self, repeating: 1)
        block.deallocate()
        let highest = try #require(ProcessMemory.highest)
        // Other tests may have freed some of theirs meanwhile.
        #expect(highest > before + UInt64(size / 2))
        #expect(highest < before + 4 << 30)
    }
}
