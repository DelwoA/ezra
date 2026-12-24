import EzraInference
import SwiftUI

/// Downloads a language model and measures how it does on this iPhone, before anything in Ezra depends on it.
struct LanguageModelTestView: View {
    let tester: LanguageModelTester
    let settings: AppSettings
    @State private var asksToDownload = false
    @State private var asksToDelete = false
    @State private var hasCopied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(
                    "Shows whether this iPhone can run a language model beside the speech model. Dictation does not use the language model."
                )
                .font(.footnote)
                .foregroundStyle(EzraTheme.muted)
                .padding(.horizontal, 4)
                model
                test
                if let report = settings.languageModelReport { result(report) }
            }
            .padding(16)
        }
        .endsAboveTabBar()
        .background(EzraTheme.page)
        .navigationTitle("Language model test")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var size: String { tester.model.downloadSize.formatted(.byteCount(style: .file)) }

    // MARK: The model

    private var model: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveRow {
                Text(tester.model.name).font(.headline)
                Badge(Text(size))
            }
            if let progress = tester.download {
                DownloadProgress(progress: progress)
                Button("Pause", systemImage: "pause.fill") { tester.pauseDownload() }.buttonStyle(.quiet)
            } else {
                InstallStateNote(state: tester.state)
                if let error = tester.downloadError { Note(Text(error), "xmark.octagon", .error) }
                AdaptiveRow { modelActions }
            }
        }
        .card()
        // Asked again for Resume and Repair, which can be as large.
        .confirmationDialog(
            "Download \(tester.model.name)?", isPresented: $asksToDownload, titleVisibility: .visible
        ) {
            Button("Download \(size)") { tester.startDownload() }
        } message: {
            Text("The file comes from Hugging Face. You can delete it here at any time.")
        }
        .confirmationDialog(
            "Delete this model?", isPresented: $asksToDelete, titleVisibility: .visible
        ) {
            Button("Delete \(tester.model.name)", role: .destructive) { tester.delete() }
        } message: {
            Text("You can download it again at any time.")
        }
    }

    @ViewBuilder private var modelActions: some View {
        switch tester.state {
        case .notInstalled:
            Button("Download", systemImage: "arrow.down.circle") { asksToDownload = true }
                .buttonStyle(.accent)
        case .partial:
            Button("Resume", systemImage: "arrow.down.circle") { asksToDownload = true }
                .buttonStyle(.accent)
            deleteButton
        case .damaged:
            Button("Repair", systemImage: "wrench.adjustable") { asksToDownload = true }
                .buttonStyle(.accent)
            deleteButton
        case .installed:
            deleteButton
        }
    }

    private var deleteButton: some View {
        Button("Delete", systemImage: "trash", role: .destructive) { asksToDelete = true }
            .buttonStyle(.quiet)
            .disabled(tester.isRunning)
    }

    // MARK: The test

    private var test: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Test").font(.headline)
            Text(
                "The model cleans up \(FixedSentence.all.count) built-in sentences, first on the processor and then on the graphics chip. Nothing that you dictate is used. Keep this app on the screen."
            )
            .font(.footnote)
            .foregroundStyle(EzraTheme.muted)
            if tester.isRunning {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(EzraTheme.accent)
                    Text(progress).font(.footnote)
                }
                .accessibilityElement(children: .combine)
                Button("Stop", systemImage: "stop.fill") { tester.stop(.userStopped) }
                    .buttonStyle(.quiet)
                    .disabled(tester.stopReason != nil)
            } else {
                notes
                Button("Test here", systemImage: "gauge.with.needle") {
                    hasCopied = false
                    tester.start()
                }
                .buttonStyle(.accent)
                .disabled(!isInstalled || tester.obstacle != nil)
            }
        }
        .card()
    }

    private var isInstalled: Bool { if case .installed = tester.state { true } else { false } }

    private var progress: LocalizedStringKey {
        if tester.stopReason != nil { return "Stopping. This can take a few seconds." }
        guard let step = tester.step else { return "Starting" }
        return switch step.unit {
        case .processor: "Processor, sentence \(step.sentence) of \(FixedSentence.all.count)"
        case .metal: "Graphics chip, sentence \(step.sentence) of \(FixedSentence.all.count)"
        }
    }

    @ViewBuilder private var notes: some View {
        if tester.endedTheApp {
            Note(
                "The app closed during the last test. The model may need more memory than this iPhone has.",
                "memorychip", .warning)
        }
        if let error = tester.testError { Note(Text(error), "xmark.octagon", .error) }
        switch tester.obstacle {
        case .noEngine:
            Note("The Simulator cannot run this model. Use an iPhone.", "iphone.slash", .neutral)
        case .dictation:
            Note("Wait until the dictation is done.", "waveform", .neutral)
        case .speechModelLoading:
            Note("Wait until the speech model is ready.", "hourglass", .neutral)
        case nil:
            if !isInstalled {
                Note("Download the model first.", "arrow.down.circle", .neutral)
            } else if !tester.hasSpeechModel {
                Note(
                    "No speech model is loaded, so the test will show less memory than real use takes.",
                    "exclamationmark.triangle", .warning)
            }
        }
    }

    // MARK: The result

    private func result(_ report: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveRow {
                Text("Last result").font(.headline)
                Spacer(minLength: 8)
                Button(
                    hasCopied ? "Copied" : "Copy result",
                    systemImage: hasCopied ? "checkmark" : "doc.on.doc"
                ) {
                    UIPasteboard.general.string = report
                    hasCopied = true
                }
                .buttonStyle(.quiet)
            }
            Text(verbatim: report)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .accessibilityIdentifier("language-model-report")
        }
        .card()
        .onChange(of: report) { hasCopied = false }
    }
}
