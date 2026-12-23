import AVFAudio
import EzraFormatting
import Foundation
import os

/// Tries once whether iOS lets the keyboard record by itself. The hidden keyboard test uses it, and dictation does
/// not: the app records. This is the only file in the keyboard that may touch the microphone.
///
/// Each buffer is measured where it arrives and then dropped, so only a count and the loudest sample leave the audio
/// thread. Opening the microphone can take a while, so none of this runs on the main thread.
nonisolated enum MicrophoneTest {
    private struct Heard {
        var buffers = 0
        var peak: Float = 0
    }

    /// Goes through every step until one fails, whatever iOS says about the permission: the two may not agree.
    /// Turns the microphone off again before it returns, also when its task is cancelled.
    @concurrent static func record() async -> KeyboardTestReport.Recording {
        var result = KeyboardTestReport.Recording(permission: permission)
        let session = AVAudioSession.sharedInstance()
        do {
            // The same as in the app. Without mixing, the test would silence music and could end the app's session.
            try session.setCategory(
                .playAndRecord, mode: .default,
                options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            result.category = .done
        } catch {
            result.category = .failed(error)
            return result
        }

        guard !Task.isCancelled else { return result }
        // Runs last, after the engine has stopped. Also after a failed start, which can leave a part of it on.
        defer { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
        do {
            try session.setActive(true)
            result.activation = .done
        } catch {
            result.activation = .failed(error)
            return result
        }

        guard !Task.isCancelled else { return result }
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        // Without this check, `installTap` raises an exception that Swift cannot catch.
        guard format.sampleRate > 0, format.channelCount > 0, format.commonFormat == .pcmFormatFloat32 else {
            result.engine = .failed("no audio input")
            return result
        }
        let heard = OSAllocatedUnfairLock(initialState: Heard())
        // iOS calls this on its audio thread, so it must not belong to the main actor.
        engine.inputNode.installTap(onBus: 0, bufferSize: 4_096, format: format) { @Sendable buffer, _ in
            let peak = loudestSample(in: buffer)
            heard.withLock {
                $0.buffers += 1
                $0.peak = max($0.peak, peak)
            }
        }
        defer {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        do {
            try engine.start()
            result.engine = .done
        } catch {
            result.engine = .failed(error)
            return result
        }

        // Ends early when the keyboard goes away.
        try? await Task.sleep(for: .seconds(1.5))
        result.memory = memory
        let total = heard.withLock { $0 }
        result.buffers = total.buffers
        result.peak = total.peak
        return result
    }

    private static func loudestSample(in buffer: AVAudioPCMBuffer) -> Float {
        guard let channels = buffer.floatChannelData else { return 0 }
        // One buffer after the other in memory, or all channels in one, depending on the format.
        let isInterleaved = buffer.format.isInterleaved
        let channelCount = Int(buffer.format.channelCount)
        let samples = Int(buffer.frameLength) * (isInterleaved ? channelCount : 1)
        var peak: Float = 0
        for channel in 0..<(isInterleaved ? 1 : channelCount) {
            for index in 0..<samples { peak = max(peak, abs(channels[channel][index])) }
        }
        return peak
    }

    private static var permission: KeyboardTestReport.Permission {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .undetermined: .notAsked
        case .denied: .denied
        @unknown default: .denied
        }
    }

    // MARK: This process and this phone

    /// What iOS counts against the limit of the keyboard, and what is left of it.
    static var memory: KeyboardTestReport.Memory {
        var info = task_vm_info_data_t()
        let size = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: size) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return .init(
            used: status == KERN_SUCCESS ? info.phys_footprint : nil, left: UInt64(os_proc_available_memory())
        )
    }

    /// Such as "iPhone13,2" for the iPhone 12.
    static var device: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
