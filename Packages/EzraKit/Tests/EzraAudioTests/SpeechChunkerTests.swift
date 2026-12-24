import EzraAudio
import Testing

@Suite struct SpeechChunkerTests {
    /// Different in every sample, so that lost or repeated audio shows.
    private func speech(seconds: Double, amplitude: Float = 0.3) -> [Float] {
        (0..<Int(seconds * 16_000)).map { amplitude * (0.5 + 0.5 * Float($0 % 997) / 997) }
    }
    private func silence(seconds: Double) -> [Float] { speech(seconds: seconds, amplitude: 0.001) }

    /// Feeds the audio in pieces, as a microphone does.
    private func chunks(_ audio: [Float], piece: Int = 1_365) -> [SpeechChunk] {
        var chunker = SpeechChunker()
        var chunks: [SpeechChunk] = []
        for start in stride(from: 0, to: audio.count, by: piece) {
            chunks += chunker.append(Array(audio[start..<min(start + piece, audio.count)]))
            #expect(chunker.pendingSamples < 28 * 16_000 + piece)
        }
        if let rest = chunker.finish() { chunks.append(rest) }
        #expect(chunker.pendingSamples == 0)
        return chunks
    }

    @Test func cutsInTheMiddleOfAPause() {
        let audio = speech(seconds: 16) + silence(seconds: 1) + speech(seconds: 5)
        let result = chunks(audio)
        #expect(result.map(\.audio.duration) == [.milliseconds(16_300), .milliseconds(5_700)])
        #expect(result.map(\.start) == [.zero, .milliseconds(16_300)])
        #expect(result.allSatisfy { !$0.isQuiet })
        #expect(result.flatMap(\.audio.samples) == audio)
    }

    @Test func aShortDictationStaysWhole() {
        let audio = speech(seconds: 6) + silence(seconds: 2) + speech(seconds: 6)
        #expect(chunks(audio).map(\.audio.samples) == [audio])
    }

    @Test func withoutAPauseItCutsAtTheQuietestPlace() {
        // A tenth of a second that is quieter, but no pause.
        let audio = speech(seconds: 25) + speech(seconds: 0.1, amplitude: 0.1) + speech(seconds: 10)
        let result = chunks(audio)
        #expect(result.first?.audio.duration == .seconds(25))
        #expect(result.flatMap(\.audio.samples) == audio)
    }

    /// Five minutes is the longest dictation. Memory must not grow with it.
    @Test(arguments: [1, 1_365, 4_800, 16_000 * 300])
    func everySampleIsInExactlyOneChunkWhateverThePieces(piece: Int) {
        // One sample at a time is slow, so that case is shorter.
        let rounds = piece == 1 ? 1 : 8
        let audio = (0..<rounds).flatMap { round in
            speech(seconds: 19.37 + Double(round)) + silence(seconds: 0.7) + speech(seconds: 8.11)
        }
        let result =
            piece == audio.count || piece > audio.count ? wholeAtOnce(audio) : chunks(audio, piece: piece)
        #expect(result.flatMap(\.audio.samples) == audio)
        #expect(result.allSatisfy { $0.audio.duration <= .seconds(28) }, "Whisper hears 30 seconds")
        #expect(result.dropLast().allSatisfy { $0.audio.duration >= .seconds(14) })
    }

    private func wholeAtOnce(_ audio: [Float]) -> [SpeechChunk] {
        var chunker = SpeechChunker()
        let first = chunker.append(audio)
        return first + [chunker.finish()].compactMap(\.self)
    }

    @Test func marksARestWithoutSpeech() {
        let result = chunks(speech(seconds: 16) + silence(seconds: 5))
        #expect(result.map(\.isQuiet) == [false, true])
    }

    /// Much quieter than the rest, but still someone speaking.
    @Test func quietSpeechIsNotDropped() {
        let result = chunks(speech(seconds: 16) + silence(seconds: 1) + speech(seconds: 5, amplitude: 0.02))
        #expect(result.map(\.isQuiet) == [false, false])
    }

    @Test func aQuietRecordingIsJudgedByItsOwnLoudness() {
        #expect(chunks(silence(seconds: 3)).map(\.isQuiet) == [false])
    }

    @Test func nothingInNothingOut() {
        #expect(chunks([]).isEmpty)
        #expect(SpeechChunker().waiting == nil)
    }

    /// Catches a look at the waiting audio that takes samples away or moves a cut, and one that judges "quiet" in
    /// another way than the cut does. The sizes leave a part of a frame at the end of almost every look.
    @Test(arguments: [1_365, 40_001]) func lookingAtTheWaitingAudioChangesNothing(piece: Int) {
        let audio =
            speech(seconds: 16) + silence(seconds: 3) + speech(seconds: 29) + silence(seconds: 1)
            + speech(seconds: 2, amplitude: 0.02) + speech(seconds: 0.03, amplitude: 0.9)
        var watched = SpeechChunker()
        var cut: [SpeechChunk] = []
        var quietLooks = 0
        for start in stride(from: 0, to: audio.count, by: piece) {
            cut += watched.append(Array(audio[start..<min(start + piece, audio.count)]))
            var copy = watched
            #expect(watched.waiting == copy.finish())
            if watched.waiting?.isQuiet == true { quietLooks += 1 }
        }
        if let rest = watched.finish() { cut.append(rest) }
        #expect(cut == chunks(audio, piece: piece))
        #expect(quietLooks > 0, "the pause after the first cut is quiet")
    }

    // MARK: Following

    private var shortLimits: SpeechChunker.Limits {
        var limits = SpeechChunker.Limits()
        limits.shortest = .seconds(5)
        limits.longest = .seconds(10)
        limits.pause = .milliseconds(300)
        return limits
    }

    /// Catches a second chunker that loses or repeats what waits in the first one, and one that counts its time from
    /// another start.
    @Test func followingTakesTheWaitingAudioAlong() {
        var chunker = SpeechChunker()
        let first = chunker.append(speech(seconds: 16) + silence(seconds: 1) + speech(seconds: 7))
        #expect(first.map(\.end) == [.milliseconds(16_300)])
        let more = silence(seconds: 0.5) + speech(seconds: 2)
        _ = chunker.append(Array(more.dropLast(16_000)))

        var (next, chunks) = chunker.following(limits: shortLimits)
        chunks += next.append(Array(more.suffix(16_000)))
        #expect(chunks.map(\.start) == [.milliseconds(16_300)])
        #expect(chunks.map(\.end) == [.milliseconds(24_200)], "in the short pause")
        #expect(next.waiting?.start == .milliseconds(24_200))
        _ = chunker.append(Array(more.suffix(16_000)))
        let samples = chunks.flatMap(\.audio.samples) + (next.waiting?.audio.samples ?? [])
        #expect(samples == chunker.waiting?.audio.samples)
    }

    /// Catches a quiet room that is taken for speech because the second chunker never heard the voice.
    @Test func followingKnowsHowLoudTheVoiceWas() {
        var chunker = SpeechChunker()
        #expect(chunker.append(speech(seconds: 16) + silence(seconds: 1)).count == 1)
        var next = chunker.following(limits: shortLimits).chunker
        #expect(next.append(silence(seconds: 6)).map(\.isQuiet) == [true])
        #expect(next.waiting?.isQuiet == true)
    }
}
