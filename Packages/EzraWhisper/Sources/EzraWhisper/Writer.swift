import Accelerate
import Foundation

/// Whisper's writer, as seen by the rules around it: it reads one token and says how likely each token is to come next.
protocol NextToken: AnyObject {
    /// The most tokens that it keeps in mind.
    var context: Int { get }
    /// The scores after the last step, one for each token.
    var scores: [Float] { get set }
    /// Where in the sound the last token looked, as shares that add up to 1.
    var attention: [Float16] { get }
    /// Reads the token at an index of the text. The tokens before it must have been read, in order.
    func read(_ token: Int, at index: Int) throws
}

/// What Whisper wrote for one window of sound.
struct Written: Equatable {
    /// From the start token to the end token.
    var tokens: [Int]
    /// How sure Whisper was, as the average logarithm of the probabilities. 0 is certain.
    var sureness: Float
    /// The probability that nobody spoke.
    var silence: Float

    var isSilence: Bool { silence > 0.6 && sureness < -1 }
    /// Text that repeats itself or that Whisper was not sure of.
    var isWeak: Bool {
        !isSilence && (Self.repetition(in: tokens.filter(Token.isWord)) > 2.4 || sureness < -1)
    }

    /// How much smaller the tokens get when they are packed. Text that repeats itself packs well.
    static func repetition(in tokens: [Int]) -> Float {
        let data = tokens.map(Int32.init).withUnsafeBufferPointer { Data(buffer: $0) }
        guard let packed = try? (data as NSData).compressed(using: .zlib) else { return .infinity }
        return Float(data.count) / Float(packed.length)
    }
}

/// Lets Whisper write down one window of sound, token by token.
struct Writer {
    let model: any NextToken

    /// - Parameter seconds: how long the whole sound is.
    func write(_ care: Whisper.Care, seconds: Double, isCancelled: () -> Bool) throws -> Written {
        switch care {
        case .draft:
            // For text that repeats itself without an end. Fast speech has four to five tokens a second.
            let limit = min(model.context, 10 + Int(seconds * 8))
            return try attempt(warmth: 0, writesTimes: false, limit: limit, isCancelled: isCancelled)
        case .full:
            // A weak text is tried again with more and more chance in it, as OpenAI does it.
            for warmth in [0, 0.2, 0.4, 0.6, 0.8] as [Float] {
                let written = try attempt(
                    warmth: warmth, writesTimes: true, limit: model.context, isCancelled: isCancelled)
                if !written.isWeak { return written }
            }
            return try attempt(warmth: 1, writesTimes: true, limit: model.context, isCancelled: isCancelled)
        }
    }

    /// - Parameters:
    ///   - warmth: 0 always takes the likeliest token. More gives the next four a chance.
    ///   - writesTimes: whether Whisper also writes when each part was said.
    private func attempt(
        warmth: Float, writesTimes: Bool, limit: Int, isCancelled: () -> Bool
    ) throws -> Written {
        var tokens = [Token.start, writesTimes ? Token.zeroSeconds : Token.noTimes]
        let begin = tokens.count
        let last = model.context - 1
        var next = Token.start
        var shares: [Float] = []
        var silence = Float(0)
        var glance = Glance()

        for index in 0..<min(begin - 1 + limit, last) {
            if isCancelled() { throw CancellationError() }
            if index < begin {
                // Whisper may choose another first time than 0.00.
                if index == begin - 1, writesTimes, Token.isTime(next) {
                    tokens[index] = next
                } else {
                    next = tokens[index]
                }
            }
            try model.read(next, at: index)
            if index == 0 { silence = probability(of: Token.noSpeech) }
            if writesTimes { applyRulesForTimes(to: tokens, begin: begin, isFirst: index == begin - 2) }
            let choice = try choose(warmth: warmth)
            next = choice.token

            guard index >= begin - 1 else {
                glance.add(model.attention, isWord: false)
                continue
            }
            let isOver = next == Token.end || tokens.count >= last
            if !isOver || next == Token.end {
                glance.add(model.attention, isWord: Token.isWord(next))
                tokens.append(next)
                shares.append(choice.share)
            }
            if isOver { break }
        }

        if let first = tokens[begin...].firstIndex(where: Token.isWord),
            glance.neverMoved(silence: silence, sureness: shares[first - begin])
        {
            tokens.removeSubrange(begin...)
            shares = []
        }
        if tokens.last != Token.end {
            tokens.append(Token.end)
            shares.append(0)
        }
        return Written(
            tokens: tokens, sureness: shares.reduce(0, +) / Float(max(1, shares.count)), silence: silence)
    }

    /// Times come in pairs, never go back, and are taken when they are likelier together than any word.
    ///
    /// - Parameter begin: where the text begins, after the first time.
    private func applyRulesForTimes(to tokens: [Int], begin: Int, isFirst: Bool) {
        let written = tokens[begin...]
        let (zero, all) = (Token.zeroSeconds, model.scores.count)
        hide(Token.noTimes..<(Token.noTimes + 1))
        if let last = written.last {
            let isTime = Token.isTime(last)
            let isPair = written.count < 2 || Token.isTime(written[written.endIndex - 2])
            if isTime { hide(isPair ? zero..<all : 0..<Token.end) }
            // The first time counts too. WhisperKit forgets it, and a part could end before it began.
            if let latest = tokens.last(where: Token.isTime) {
                hide(zero..<(isTime && !isPair ? latest : latest + 1))
            }
        }
        if areTimesLikelier() { hide(0..<zero) }
        // The first words come within the first second.
        if isFirst { hide((Token.time(1) + 1)..<all) }
    }

    private func hide(_ tokens: Range<Int>) {
        let tokens = tokens.clamped(to: model.scores.indices)
        guard !tokens.isEmpty else { return }
        model.scores.withUnsafeMutableBufferPointer {
            vDSP.fill(&$0[tokens], with: -.infinity)
        }
    }

    private func areTimesLikelier() -> Bool {
        model.scores.withUnsafeBufferPointer { scores in
            let times = scores[Token.zeroSeconds...]
            let best = vDSP.maximum(times)
            guard best > -.infinity else { return false }
            let sum = vDSP.sum(vForce.exp(vDSP.add(-best, times)))
            return best + log(sum) > vDSP.maximum(scores[..<Token.zeroSeconds])
        }
    }

    /// The next token, and the logarithm of its probability.
    private func choose(warmth: Float) throws -> (token: Int, share: Float) {
        let scores = warmth == 0 ? model.scores : vDSP.divide(model.scores, warmth)
        let (best, score) = vDSP.indexOfMaximum(scores)
        let shares = vForce.exp(vDSP.add(-score, scores))
        let sum = vDSP.sum(shares)
        // Numbers that are none would become a text of exclamation marks, the first token.
        guard sum.isFinite else { throw WhisperError.noAnswer }
        guard warmth != 0 else { return (Int(best), -log(sum)) }

        var left = shares
        var top: [Int] = []
        for _ in 0..<5 {
            let index = Int(vDSP.indexOfMaximum(left).0)
            top.append(index)
            left[index] = -1
        }
        var luck = Float.random(in: 0..<1) * top.reduce(0) { $0 + shares[$1] }
        let token = top.first { index in
            luck -= shares[index]
            return luck < 0
        }
        let chosen = token ?? top[0]
        return (chosen, log(shares[chosen] / sum))
    }

    private func probability(of token: Int) -> Float {
        let best = vDSP.maximum(model.scores)
        return exp(model.scores[token] - best) / vDSP.sum(vForce.exp(vDSP.add(-best, model.scores)))
    }
}

/// Notices words that Whisper made up in silence: each was chosen while it looked at the same moment as for the token
/// before them.
private struct Glance {
    private var before: [Float16] = []
    private var least = Float.infinity

    /// - Parameters:
    ///   - attention: where Whisper looked when it chose a token.
    ///   - isWord: whether that token is a word.
    mutating func add(_ attention: [Float16], isWord: Bool) {
        guard isWord else {
            if least == .infinity { before = attention }
            return
        }
        least = min(least, zip(before, attention).reduce(0) { $0 + Float(min($1.0, $1.1)) })
    }

    /// - Parameter sureness: of the first word.
    func neverMoved(silence: Float, sureness: Float) -> Bool {
        // Chosen by the authors of WhisperKit.
        silence < 1e-6 ? sureness < -1 && least > 0.5 : sureness < -1.5 && least > 0.7
    }
}
