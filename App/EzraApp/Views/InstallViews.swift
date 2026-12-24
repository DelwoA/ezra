import EzraInference
import SwiftUI

/// One line about a model, with a picture that carries the tone.
struct Note: View {
    let text: Text
    let symbol: String
    let tone: Tone

    init(_ text: LocalizedStringKey, _ symbol: String, _ tone: Tone) {
        self.init(Text(text), symbol, tone)
    }

    init(_ text: Text, _ symbol: String, _ tone: Tone) {
        self.text = text
        self.symbol = symbol
        self.tone = tone
    }

    var body: some View {
        Label {
            text
        } icon: {
            Image(systemName: symbol).foregroundStyle(tone.color).accessibilityHidden(true)
        }
        .font(.footnote)
    }
}

/// What is on the phone. Shows nothing for a model that is not.
struct InstallStateNote: View {
    let state: ModelStorage.State

    var body: some View {
        switch state {
        case .installed(let date):
            Note(
                "Verified on \(date.formatted(date: .abbreviated, time: .omitted))", "checkmark.shield",
                .success)
        case .damaged:
            Note("Files are missing or out of date. Tap Repair.", "exclamationmark.triangle", .warning)
        case .partial(let bytes):
            Note("Paused. \(bytes.formatted(.byteCount(style: .file))) saved.", "pause.circle", .neutral)
        case .notInstalled:
            EmptyView()
        }
    }
}

struct DownloadProgress: View {
    let progress: InstallProgress

    var body: some View {
        ProgressView(value: progress.fraction) {
            AdaptiveRow {
                Text(progress.isVerifying ? "Checking files" : "Downloading")
                Spacer(minLength: 8)
                Text(
                    "\(progress.completedBytes.formatted(.byteCount(style: .file))) of \(progress.totalBytes.formatted(.byteCount(style: .file)))"
                )
                .monospacedDigit()
            }
            .font(.footnote)
            .foregroundStyle(EzraTheme.secondary)
        }
        .progressViewStyle(CapsuleProgressStyle())
    }
}

private struct CapsuleProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 6) {
            configuration.label
            Capsule().fill(EzraTheme.raised)
                .overlay(alignment: .leading) {
                    GeometryReader { space in
                        Capsule().fill(EzraTheme.accent)
                            .frame(width: space.size.width * (configuration.fractionCompleted ?? 0))
                    }
                }
                .frame(height: 6)
                .clipShape(.capsule)
        }
    }
}
