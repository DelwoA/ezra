#if os(iOS)
    import AVFAudio
    import Synchronization

    /// The microphone. The app must have permission, and must be in the foreground when it starts.
    public final class MicrophoneSource: AudioSource {
        private struct Capture {
            let engine: AVAudioEngine
            let pipe: Pipe
            let observers: [any NSObjectProtocol]
        }

        private let capture = Mutex<Capture?>(nil)

        public init() {}

        public enum Permission: Equatable, Sendable {
            case notAsked
            case granted
            /// Only the Settings app can change this.
            case denied
        }

        public static var permission: Permission {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: .granted
            case .undetermined: .notAsked
            case .denied: .denied
            @unknown default: .denied
            }
        }

        /// Asks the user the first time. After that, iOS answers without asking.
        public static func requestPermission() async -> Bool {
            await AVAudioApplication.requestRecordPermission()
        }

        public func start() throws -> AsyncThrowingStream<[Float], any Error> {
            stop()
            let session = AVAudioSession.sharedInstance()
            do {
                // A session can last an hour, so music in other apps must go on, and must not move to the
                // earpiece. `record` would silence it and cannot be mixed.
                try session.setCategory(
                    .playAndRecord, mode: .default,
                    options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
                // iOS mutes haptics during a recording unless the recording app asks otherwise.
                try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
                try session.setActive(true)
            } catch {
                throw AudioError.microphoneUnavailable
            }

            let engine = AVAudioEngine()
            let format = engine.inputNode.outputFormat(forBus: 0)
            // Without this check, `installTap` raises an exception that Swift cannot catch.
            guard format.sampleRate > 0, format.channelCount > 0 else {
                Self.deactivate()
                throw AudioError.microphoneUnavailable
            }
            let (stream, continuation) = AsyncThrowingStream<[Float], any Error>.makeStream()
            let pipe: Pipe
            do {
                pipe = Pipe(try SampleConverter(sampleRate: format.sampleRate), continuation)
            } catch {
                Self.deactivate()
                throw error
            }
            engine.inputNode.installTap(onBus: 0, bufferSize: 4_096, format: format) { buffer, _ in
                pipe.push(buffer)
            }
            engine.prepare()
            do {
                try engine.start()
            } catch {
                engine.inputNode.removeTap(onBus: 0)
                Self.deactivate()
                throw AudioError.microphoneUnavailable
            }
            capture.withLock { $0 = Capture(engine: engine, pipe: pipe, observers: observe(engine)) }
            return stream
        }

        public func stop() {
            end(with: nil)
        }

        private func end(with error: AudioError?) {
            let ended = capture.withLock { capture in
                defer { capture = nil }
                return capture
            }
            guard let ended else { return }
            ended.observers.forEach(NotificationCenter.default.removeObserver)
            ended.engine.inputNode.removeTap(onBus: 0)
            ended.engine.stop()
            ended.pipe.close(with: error)
            Self.deactivate()
        }

        /// Lets music in other apps continue.
        private static func deactivate() {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }

        private func observe(_ engine: AVAudioEngine) -> [any NSObjectProtocol] {
            let interrupted: @Sendable (Notification) -> Void = { [weak self] _ in
                // On another queue, because these can arrive on a thread that `stop` waits for.
                DispatchQueue.global().async { [weak self] in self?.end(with: .interrupted) }
            }
            let center = NotificationCenter.default
            return [
                center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil)
                {
                    let type = $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    if type == AVAudioSession.InterruptionType.began.rawValue { interrupted($0) }
                },
                center.addObserver(
                    forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil,
                    using: interrupted),
                // The input changed, for example because a headset was disconnected. The engine has stopped.
                center.addObserver(
                    forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil, using: interrupted
                ),
            ]
        }
    }

    /// Runs on the audio thread: converts each buffer and passes it on.
    private final class Pipe: Sendable {
        private let converter: Mutex<SampleConverter?>
        private let continuation: AsyncThrowingStream<[Float], any Error>.Continuation

        init(
            _ converter: SampleConverter,
            _ continuation: AsyncThrowingStream<[Float], any Error>.Continuation
        ) {
            self.converter = Mutex(converter)
            self.continuation = continuation
        }

        func push(_ buffer: AVAudioPCMBuffer) {
            do {
                let samples = try converter.withLock { try $0?.convert(buffer) }
                if let samples, !samples.isEmpty { continuation.yield(samples) }
            } catch {
                continuation.finish(throwing: error)
            }
        }

        func close(with error: AudioError?) {
            let rest = converter.withLock { converter in
                defer { converter = nil }
                return try? converter?.finish()
            }
            if let rest, !rest.isEmpty { continuation.yield(rest) }
            continuation.finish(throwing: error)
        }
    }
#endif
