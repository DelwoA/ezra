import EzraSetup
import SwiftUI

/// Shows what to tap in the Settings app: as a moving picture, or as a list where that is easier to follow.
struct SettingsTaps: View {
    let guide: SettingsGuide
    let appName: String
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        if reducesMotion || typeSize.isAccessibilitySize || verticalSizeClass == .compact {
            TapList(taps: guide.taps)
        } else {
            SettingsLoop(taps: guide.taps, appName: appName)
        }
    }
}

/// The taps as numbered lines.
struct TapList: View {
    private let steps: [String]

    init(taps: [SettingsGuide.Tap]) {
        self.init(steps: taps.map(\.words))
    }

    /// For a way that does not begin in Settings.
    init(steps: [String]) {
        self.steps = steps
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(index + 1, format: .number)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(EzraTheme.secondary)
                        .padding(6)
                        .frame(minWidth: 28, minHeight: 28)
                        .background(EzraTheme.raised, in: .capsule)
                    Text(step).font(.body)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: 306, alignment: .leading)
    }
}

/// A small Settings app in which a finger taps what the user has to tap, over and over.
private struct SettingsLoop: View {
    let taps: [SettingsGuide.Tap]
    let appName: String
    @State private var scene = Scene()

    private struct Scene {
        var words = ""
        var showsKeyboards = false
        var asks = false
        var on: Set<SettingsGuide.Tap.Target> = []
        var finger = Self.away
        var isPressing = false

        /// Below the edge of the window.
        static let away = CGPoint(x: 150, y: 226)
    }

    private static let move = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.6)
    private static let slide = Animation.timingCurve(0.22, 0.9, 0.3, 1, duration: 0.32)
    private var isAboutMicrophone: Bool { taps.first?.target == .microphoneSwitch }

    var body: some View {
        VStack(spacing: 14) {
            window
            Text(scene.words)
                .font(.callout.weight(.semibold))
                .frame(minHeight: 24)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(taps.map(\.words).joined(separator: ". ")))
        .accessibilityIdentifier("settings-taps")
        .task { while !Task.isCancelled { await play() } }
    }

    // MARK: The film

    private func play() async {
        scene = Scene()
        // The keyboard is on already if only Full Access is missing.
        if !taps.contains(where: { $0.target == .keyboardSwitch }) { scene.on = [.keyboardSwitch] }
        scene.words = taps.first?.words ?? ""
        await pause(0.7)
        for tap in taps {
            guard !Task.isCancelled else { return }
            scene.words = tap.words
            withAnimation(Self.move) { scene.finger = Self.place(of: tap.target) }
            guard tap.target != .back else { return await pause(2.1) }
            await pause(1)
            withAnimation(.easeOut(duration: 0.18)) { scene.isPressing = true }
            await pause(0.25)
            withAnimation(Self.slide) { apply(tap.target) }
            await pause(0.15)
            withAnimation(.easeOut(duration: 0.18)) { scene.isPressing = false }
            await pause(0.4)
        }
    }

    private func apply(_ target: SettingsGuide.Tap.Target) {
        switch target {
        case .keyboardsRow: scene.showsKeyboards = true
        case .fullAccessSwitch: scene.asks = true
        case .allowButton:
            scene.asks = false
            scene.on.insert(.fullAccessSwitch)
        case .keyboardSwitch, .microphoneSwitch: scene.on.insert(target)
        case .pasteRow, .back: break
        }
    }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    // MARK: The picture

    private static let rowTop: CGFloat = 42
    private static let rowHeight: CGFloat = 44

    /// The middle of what the finger taps, in the window.
    private static func place(of target: SettingsGuide.Tap.Target) -> CGPoint {
        func row(_ index: CGFloat, x: CGFloat) -> CGPoint {
            CGPoint(x: x, y: rowTop + rowHeight / 2 + index * (rowHeight + 6))
        }
        return switch target {
        // The clipboard page shows its taps as a list, so there is no picture of the paste row yet.
        case .keyboardsRow, .pasteRow: row(2, x: 265)
        case .keyboardSwitch, .microphoneSwitch: row(0, x: 253)
        case .fullAccessSwitch: row(1, x: 253)
        case .allowButton: CGPoint(x: 200, y: 123)
        case .back: Scene.away
        }
    }

    private var window: some View {
        ZStack(alignment: .topLeading) {
            panel(Text(verbatim: appName)) {
                if isAboutMicrophone {
                    row(Text("Microphone"), .microphoneSwitch)
                    blank
                    blank
                } else {
                    blank
                    blank
                    row(Text("Keyboards")) {
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(EzraTheme.muted)
                    }
                }
            }
            .offset(x: scene.showsKeyboards ? -120 : 0)
            .opacity(scene.showsKeyboards ? 0 : 1)
            panel(Text("Keyboards")) {
                row(Text(verbatim: appName), .keyboardSwitch)
                row(Text("Allow Full Access"), .fullAccessSwitch)
            }
            .offset(x: scene.showsKeyboards ? 0 : 300)
            .opacity(scene.showsKeyboards ? 1 : 0)
            alert
                .scaleEffect(scene.asks ? 1 : 1.08)
                .opacity(scene.asks ? 1 : 0)
                .offset(x: 40, y: 44)
            finger
        }
        .frame(width: 300, height: 196, alignment: .topLeading)
        .background(EzraTheme.card)
        .clipShape(.rect(cornerRadius: 24))
        // A picture, so its texts keep the size they are drawn for.
        .dynamicTypeSize(.large)
        .foregroundStyle(EzraTheme.text)
    }

    private func panel(_ title: Text, @ViewBuilder rows: () -> some View) -> some View {
        VStack(spacing: 0) {
            title.font(.system(size: 13, weight: .semibold))
                .foregroundStyle(EzraTheme.muted)
                .frame(height: Self.rowTop - 14)
            VStack(spacing: 6) { rows() }
        }
        .padding([.top, .horizontal], 14)
        .frame(width: 300, alignment: .top)
    }

    private func row(_ name: Text, @ViewBuilder end: () -> some View) -> some View {
        HStack {
            name.font(.system(size: 15, weight: .medium))
            Spacer()
            end()
        }
        .padding(.horizontal, 12)
        .frame(height: Self.rowHeight)
        .background(EzraTheme.raised, in: .rect(cornerRadius: 12))
    }

    private func row(_ name: Text, _ target: SettingsGuide.Tap.Target) -> some View {
        let isOn = scene.on.contains(target)
        return row(name) {
            Capsule()
                .fill(isOn ? Tone.success.color : EzraTheme.track)
                .frame(width: 42, height: 25)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(.white).padding(2)
                }
        }
    }

    /// Something else is there, whatever it is on this iPhone.
    private var blank: some View {
        HStack {
            Capsule().frame(width: 96, height: 9)
            Spacer()
            Capsule().frame(width: 26, height: 9)
        }
        .foregroundStyle(EzraTheme.hairline)
        .padding(.horizontal, 12)
        .frame(height: Self.rowHeight)
    }

    private var alert: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule().frame(height: 8).padding(.horizontal, 6)
            Capsule().frame(width: 118, height: 8).padding(.horizontal, 6).padding(.top, 8)
            HStack(spacing: 6) {
                alertButton("Don't Allow")
                alertButton("Allow")
            }
            .padding(.top, 22)
        }
        .foregroundStyle(EzraTheme.muted.opacity(0.4))
        .padding(.top, 16)
        .padding([.horizontal, .bottom], 12)
        .frame(width: 220)
        .background(EzraTheme.popup, in: .rect(cornerRadius: 20))
        .shadow(color: .black.opacity(0.35), radius: 15, y: 10)
    }

    private func alertButton(_ name: LocalizedStringKey) -> some View {
        Text(name)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(EzraTheme.text)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background(EzraTheme.raised, in: .capsule)
    }

    private var finger: some View {
        Circle()
            .fill(EzraTheme.text.opacity(scene.isPressing ? 0.6 : 0.34))
            .overlay { Circle().strokeBorder(EzraTheme.text, lineWidth: 1.5) }
            .frame(width: 36, height: 36)
            .scaleEffect(scene.isPressing ? 0.72 : 1)
            .position(scene.finger)
    }
}
