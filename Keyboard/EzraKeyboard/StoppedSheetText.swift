import EzraIPC
import Foundation

/// What the sheet of a stopped dictation says. Which case it is, `StoppedSheet` has decided.
struct StoppedSheetText: Equatable {
    struct Line: Equatable {
        let text: String
        var isStrong = false
        /// Behind it, in brackets.
        var length: TimeInterval?
    }

    let title: String
    let lines: [Line]
    /// Above the last words, where they are all that is left.
    let introduction: String?

    /// For VoiceOver, which also says how long the recording is.
    var spoken: String { "\(title). \(spokenLines)" }
    var spokenLines: String {
        lines.map { [$0.text, $0.length?.spoken].compactMap(\.self).joined(separator: ", ") }
            .joined(separator: ". ")
    }

    init(_ page: StoppedSheet.Page, appName: String) {
        title =
            switch page.title {
            case .recordingStopped: String(localized: "Recording stopped")
            case .textInserted: String(localized: "Text inserted")
            case .notSaved: String(localized: "Not saved")
            case .notRecording: String(localized: "Not recording")
            case .notRecordingYet: String(localized: "Not recording yet")
            case .textIsReady: String(localized: "Your text is ready")
            case .throwItAway: String(localized: "Throw it away?")
            }
        var lines = Self.lines(for: page.fact, appName: appName)
        if let errand = page.errand {
            let text =
                switch errand {
                case .text: String(localized: "Open \(appName), and it writes the text")
                case .model: String(localized: "Open \(appName) and download a model")
                }
            // How much is missing can be read from how much is saved, and there is no room for a third line.
            lines = lines.prefix(1) + [Line(text: text)]
        }
        self.lines = lines
        introduction =
            page.words == .heard(isIntroduced: true) ? String(localized: "The last words were") : nil
    }

    private static func lines(for fact: StoppedSheet.Fact, appName: String) -> [Line] {
        switch fact {
        case .saved(let length, isLast: false):
            [Line(text: String(localized: "Your recording is saved"), isStrong: true, length: length)]
        case .saved(let length, isLast: true):
            [Line(text: String(localized: "Your last recording is saved"), isStrong: true, length: length)]
        case .recording(let length): [Line(text: String(localized: "Your recording"), length: length)]
        case .beginning(let part?):
            [
                Line(text: String(localized: "Only the first \(part.saved.spoken) are saved.")),
                Line(
                    text: String(localized: "The last \(part.missing.spoken) are missing."), isStrong: true),
            ]
        case .beginning(nil):
            [
                Line(text: String(localized: "Only the beginning is saved.")),
                Line(text: String(localized: "The rest is missing."), isStrong: true),
            ]
        case .sayItAgain: [Line(text: String(localized: "Recording stopped. Please say it again"))]
        case .noMicrophone(let failure):
            [Line(text: KeyboardStatus.reason(for: failure, appName: appName))]
        case .stopped(let time?): [Line(text: String(localized: "Recording stopped at \(time.clock)"))]
        case .stopped(nil): [Line(text: String(localized: "Recording stopped"))]
        case .fromLastDictation: [Line(text: String(localized: "From your last dictation"))]
        case .lastTextWaits: [Line(text: String(localized: "Your last text is still waiting"))]
        case .mayBeInserted:
            [
                Line(
                    text: String(
                        localized: "It may already be in your text. Check before you insert it."))
            ]
        case .textOfLastDictation: [Line(text: String(localized: "The text of your last dictation"))]
        case .firstPart(let length):
            [Line(text: String(localized: "The first \(length.spoken) of your recording"))]
        }
    }
}

extension TimeInterval {
    /// "0:42"
    var clock: String {
        let seconds = wholeSeconds
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// "42 seconds"
    var spoken: String {
        Duration.seconds(wholeSeconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }

    private var wholeSeconds: Int { max(0, Int(self)) }
}
