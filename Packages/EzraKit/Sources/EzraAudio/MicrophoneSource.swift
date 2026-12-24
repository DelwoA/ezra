#if os(iOS)
    import AVFAudio
    import Synchronization

    /// The microphone. The app must have permission, and must be in the foreground when it starts.
    public final class MicrophoneSource: AudioSource {
        private struct Capture {
            let engine: AVAudioEngine
            let pipe: Pipe
            let notices: InterruptionNotices
            /// Ends the capture when the microphone goes silent without a notice.
            let watch: Task<Void, Never>
        }

        private typealias Pipe = MicrophonePipe<ContinuousClock>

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
                // A call that rings as a banner then takes the microphone only if the user accepts it. This is a wish,
                // and recording works without it. iOS may silence the ringtone of such a call for the whole session.
                try? session.setPrefersNoInterruptionsFromSystemAlerts(true)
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
                let converter = try SampleConverter(sampleRate: format.sampleRate)
                pipe = Pipe(converter, continuation, clock: ContinuousClock())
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
            capture.withLock {
                $0 = Capture(
                    engine: engine, pipe: pipe,
                    notices: InterruptionNotices(Self.notices(about: engine)) { [weak self] in
                        self?.end(pipe, with: .interrupted)
                    },
                    watch: Task { [weak self] in
                        if await pipe.waitForSilence() { self?.end(pipe, with: .microphoneUnavailable) }
                    })
            }
            return stream
        }

        public func stop() {
            end(nil, with: nil)
        }

        /// - Parameter pipe: of the capture that failed. Its report can come late, and must not end the next capture. Nil
        ///   ends any.
        private func end(_ pipe: Pipe?, with error: AudioError?) {
            let ended = capture.withLock { capture -> Capture? in
                guard pipe == nil || capture?.pipe === pipe else { return nil }
                defer { capture = nil }
                return capture
            }
            guard let ended else { return }
            ended.watch.cancel()
            ended.notices.stop()
            ended.engine.inputNode.removeTap(onBus: 0)
            ended.engine.stop()
            ended.pipe.close(with: error)
            Self.deactivate()
        }

        /// Lets music in other apps continue.
        private static func deactivate() {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }

        private static func notices(about engine: AVAudioEngine) -> [InterruptionNotices.Notice] {
            var notices: [InterruptionNotices.Notice] = [
                .init(name: AVAudioSession.interruptionNotification) {
                    let type = $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    return type == AVAudioSession.InterruptionType.began.rawValue
                },
                .init(name: AVAudioSession.mediaServicesWereResetNotification),
                // The input changed, for example because a headset was disconnected. The engine has stopped.
                .init(name: .AVAudioEngineConfigurationChange, object: engine),
            ]
            if #available(iOS 27, *) {
                // Takes the place of the first one, which still arrives.
                notices.append(
                    .init(name: AVAudioSession.didBecomeInactiveNotification) {
                        // `deactivate` brings this notice too.
                        let context = $0.userInfo?[AVAudioSession.deactivationContextKey]
                        return (context as? AVAudioSession.DeactivationContext)?.source == .system
                    })
            }
            return notices
        }
    }
#endif
