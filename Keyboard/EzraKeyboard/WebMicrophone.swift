import EzraAudio
import Foundation
import Synchronization
import UIKit
import WebKit

/// The microphone of the keyboard. iOS gives an extension none, but it gives one to a web page inside it, so a hidden page
/// records and passes the sound on.
///
/// The page is the text below and nothing else. It loads nothing, and its rules forbid it to reach any server. The sound
/// goes to `DictationRecorder` like that of any other microphone and stays on the iPhone.
final class WebMicrophone: NSObject {
    /// One recording.
    private final class Run {
        let number: Int
        let sound: WebSound.Continuation
        let startedAt = ContinuousClock.now
        /// Nil until the first sound that is not silence.
        var lastSoundAt: ContinuousClock.Instant?
        var isStopping = false

        init(number: Int, sound: WebSound.Continuation) {
            self.number = number
            self.sound = sound
        }

        /// iOS can let go of the whole keyboard in the middle. Whoever records would wait for ever, and never write the text.
        deinit { sound.finish(throwing: AudioError.interrupted) }
    }

    /// Longer than the slowest start on an iPhone 12.
    private static let longestStart = Duration.seconds(4)
    /// The page delivers ten times a second.
    private static let longestGap = Duration.seconds(3)
    /// The page passes on what it still has. If it does not answer, the recording ends without that.
    private static let longestEnd = Duration.milliseconds(600)
    /// Never asked for: nothing is loaded from it. A page without a secure address gets no microphone.
    private static let address = "keyboard.invalid"

    private let web = WebSource()
    private let parent: () -> UIView?
    private var page: WKWebView?
    private var isLoaded = false
    private var run: Run?
    private var runs = 0
    private var watch: Task<Void, Never>?

    /// - Parameter parent: the view that holds the page, which has to be on the screen.
    init(in parent: @escaping () -> UIView?) {
        self.parent = parent
        super.init()
        // It ends with `web`, which the recorder keeps.
        Task { [weak self, orders = web.orders] in
            for await order in orders {
                switch order {
                case .start(let sound):
                    if let self { start(sound) } else { sound.finish(throwing: AudioError.interrupted) }
                case .stop: self?.stop()
                }
            }
        }
    }

    /// For the recorder.
    var source: any AudioSource { web }

    /// Call when the keyboard is on the screen, so that the first tap does not have to wait for the page.
    func load() {
        guard page == nil, let parent = parent() else { return }
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(Messages(to: self), name: "keyboard")
        // WebKit gives the microphone only to a page that can be seen, and this one is a dot that nobody notices.
        let page = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        page.alpha = 0.01
        page.isUserInteractionEnabled = false
        page.accessibilityElementsHidden = true
        page.uiDelegate = self
        page.navigationDelegate = self
        parent.addSubview(page)
        self.page = page
        var address = URLComponents()
        address.scheme = "https"
        address.host = Self.address
        page.loadHTMLString(Self.html, baseURL: address.url)
    }

    /// Call when the keyboard has left the screen and nothing records any more.
    func unload() {
        end(AudioError.interrupted)
        page?.configuration.userContentController.removeAllScriptMessageHandlers()
        page?.removeFromSuperview()
        page = nil
        isLoaded = false
    }

    // MARK: One recording

    private func start(_ sound: WebSound.Continuation) {
        end(AudioError.interrupted)
        load()
        runs += 1
        run = Run(number: runs, sound: sound)
        guard page != nil else { return end(AudioError.microphoneUnavailable) }
        if isLoaded { tell("start(\(runs))") }
        watch?.cancel()
        watch = Task { [weak self] in
            while !Task.isCancelled, let self {
                check()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func stop() {
        guard let run, !run.isStopping else { return }
        run.isStopping = true
        tell("stop(\(run.number))")
        Task { [weak self, number = run.number] in
            try? await Task.sleep(for: Self.longestEnd)
            guard self?.run?.number == number else { return }
            self?.abandon(nil)
        }
    }

    private func check() {
        guard let run, !run.isStopping else { return }
        if let last = run.lastSoundAt {
            if .now - last > Self.longestGap { abandon(.interrupted) }
        } else if .now - run.startedAt > Self.longestStart {
            abandon(.microphoneUnavailable)
        }
    }

    /// The page does not answer, so it may not hear either that it has to let go of the microphone. Without a page there is
    /// no microphone. The next tap makes a new one.
    private func abandon(_ error: AudioError?) {
        end(error)
        unload()
    }

    /// - Parameter error: nil if the user has stopped it.
    private func end(_ error: AudioError?) {
        guard let run else { return }
        self.run = nil
        watch?.cancel()
        watch = nil
        run.sound.finish(throwing: error)
        // It lets go of the microphone. If it has done that already, nothing happens.
        tell("close(\(run.number))")
    }

    private func tell(_ script: String) { page?.evaluateJavaScript(script) }

    // MARK: What the page says

    fileprivate func hear(_ message: Any) {
        guard let message = message as? [String: Any] else { return }
        if message["loaded"] != nil {
            isLoaded = true
            if let run { tell(run.isStopping ? "close(\(run.number))" : "start(\(run.number))") }
            return
        }
        // Not of an earlier recording.
        guard let run, message["run"] as? Int == run.number else { return }
        if let sound = message["sound"] as? String {
            hear(sound)
        } else if message["ended"] != nil {
            end(nil)
        } else if message["lost"] != nil {
            end(AudioError.interrupted)
        } else if let name = message["failed"] as? String {
            end(Self.error(named: name))
        }
    }

    private func hear(_ sound: String) {
        guard let data = Data(base64Encoded: sound) else { return }
        let samples = data.withUnsafeBytes { bytes in
            (0..<bytes.count / 2).map {
                let sample = bytes.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)
                return Float(Int16(littleEndian: sample)) / Float(Int16.max)
            }
        }
        if run?.lastSoundAt == nil {
            // Until the first real sound nobody may believe that the microphone hears anything. A muted one sends zeros.
            guard samples.contains(where: { $0 != 0 }) else { return }
        }
        run?.lastSoundAt = .now
        run?.sound.yield(samples)
    }

    /// The names are those of the web standard.
    private static func error(named name: String) -> AudioError {
        switch name {
        case "NotAllowedError": .microphoneDenied
        case "NotReadableError", "AbortError": .microphoneInUse
        case "NotSupportedError", "NotFoundError": .microphoneBlocked
        default: .microphoneUnavailable
        }
    }
}

extension WebMicrophone: WKUIDelegate, WKNavigationDelegate {
    /// iOS has asked the user for the microphone already, in the app.
    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decisionHandler(type == .microphone && origin.host == Self.address ? .grant : .deny)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The next tap makes a new one.
        unload()
    }
}

/// The page keeps this one, and not the microphone, which could not go otherwise.
private final class Messages: NSObject, WKScriptMessageHandler {
    private weak var microphone: WebMicrophone?

    init(to microphone: WebMicrophone) { self.microphone = microphone }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        microphone?.hear(message.body)
    }
}

private typealias WebSound = AsyncThrowingStream<[Float], any Error>

/// What the recorder sees, which does not run on the main actor. Orders stay in order.
nonisolated private final class WebSource: AudioSource {
    enum Order: Sendable {
        case start(WebSound.Continuation)
        case stop
    }

    let orders: AsyncStream<Order>
    private let send: AsyncStream<Order>.Continuation

    init() { (orders, send) = AsyncStream.makeStream(of: Order.self) }

    deinit { send.finish() }

    func start() -> WebSound {
        let (stream, continuation) = WebSound.makeStream()
        send.yield(.start(continuation))
        return stream
    }

    func stop() { send.yield(.stop) }
}

extension WebMicrophone {
    /// `start` records run `n` and sends its sound: 16 kHz, 16 bit, a tenth of a second at a time. `stop` sends the rest and
    /// lets go of the microphone, and `close` only lets go.
    fileprivate static let html = """
        <!doctype html><meta charset=utf-8>
        <meta http-equiv=Content-Security-Policy content="default-src 'none'; script-src 'unsafe-inline' blob:; worker-src blob:">
        <script>
        const say = message => webkit.messageHandlers.keyboard.postMessage(message)
        const code = `registerProcessor('ear', class extends AudioWorkletProcessor {
          constructor() {
            super()
            this.out = []; this.step = sampleRate / 16000; this.at = 0; this.sum = 0; this.count = 0
            this.port.onmessage = () => { this.send(); this.port.postMessage(null) }
          }
          send() {
            const sound = Int16Array.from(this.out)
            this.out = []
            if (sound.length) this.port.postMessage(sound.buffer, [sound.buffer])
          }
          process(inputs) {
            for (const value of inputs[0][0] || []) {
              this.sum += value; this.count++; this.at++
              if (this.at < this.step) continue
              this.at -= this.step
              this.out.push(Math.max(-1, Math.min(1, this.sum / this.count)) * 32767)
              this.sum = 0; this.count = 0
            }
            if (this.out.length >= 1600) this.send()
            return true
          }
        })`
        let run = 0, stream, context, voice, ear
        function letGo() {
          if (stream) stream.getTracks().forEach(track => { track.onended = null; track.stop() })
          if (context) { context.onstatechange = null; context.close() }
          stream = context = voice = ear = undefined
        }
        function close(n) { if (run === n) { run = 0; letGo() } }
        async function start(n) {
          letGo()
          run = n
          try {
            if (!navigator.mediaDevices) throw { name: 'NotSupportedError' }
            if (navigator.audioSession) navigator.audioSession.type = 'play-and-record'
            const mine = await navigator.mediaDevices.getUserMedia({ audio: {
              echoCancellation: false, noiseSuppression: false, autoGainControl: false } })
            if (run !== n) return mine.getTracks().forEach(track => track.stop())
            stream = mine
            stream.getAudioTracks()[0].onended = () => say({ run: n, lost: 'track' })
            const place = context = new AudioContext()
            await place.resume()
            const module = URL.createObjectURL(new Blob([code], { type: 'text/javascript' }))
            await place.audioWorklet.addModule(module)
            URL.revokeObjectURL(module)
            if (run !== n) return
            place.onstatechange = () => { if (place.state === 'interrupted') say({ run: n, lost: 'context' }) }
            ear = new AudioWorkletNode(place, 'ear')
            ear.port.onmessage = event => {
              if (!event.data) { say({ run: n, ended: true }); return close(n) }
              let text = ''
              for (const byte of new Uint8Array(event.data)) text += String.fromCharCode(byte)
              say({ run: n, sound: btoa(text) })
            }
            // Nothing is processed that does not end at the speaker, so it does, without a sound.
            const quiet = place.createGain()
            quiet.gain.value = 0
            // Kept, or WebKit may let go of it in the middle.
            voice = place.createMediaStreamSource(stream)
            voice.connect(ear).connect(quiet).connect(place.destination)
          } catch (error) {
            if (run !== n) return
            say({ run: n, failed: error.name })
            close(n)
          }
        }
        function stop(n) {
          if (run !== n) return
          if (ear) return ear.port.postMessage(null)
          say({ run: n, ended: true })
          close(n)
        }
        say({ loaded: true })
        </script>
        """
}
