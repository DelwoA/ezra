import SwiftUI

/// Draws itself once when a step is done. Before that, it is a dashed circle.
struct Tick: View {
    let isOn: Bool
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            if isOn {
                DrawnTick(size: size)
            } else {
                Circle()
                    .inset(by: size / 14)
                    .stroke(
                        EzraTheme.muted,
                        style: StrokeStyle(lineWidth: size * 0.065, dash: [size * 0.107, size * 0.121]))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct DrawnTick: View {
    let size: CGFloat
    @State private var drawn = 0.0
    @State private var glows = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        Circle()
            .fill(Tone.success.soft)
            .overlay {
                CheckMark()
                    .trim(to: drawn)
                    .stroke(
                        Tone.success.color,
                        style: StrokeStyle(lineWidth: size * 0.107, lineCap: .round, lineJoin: .round)
                    )
                    .padding(size * 0.285)
            }
            .background { Circle().fill(EzraTheme.accent).blur(radius: 9).opacity(glows ? 0.25 : 0) }
            .onAppear {
                guard !reducesMotion else {
                    drawn = 1
                    return
                }
                withAnimation(.easeOut(duration: 0.34).delay(0.08)) { drawn = 1 }
                withAnimation(.easeOut(duration: 0.4)) {
                    glows = true
                } completion: {
                    withAnimation(.easeOut(duration: 0.7)) { glows = false }
                }
            }
    }
}

nonisolated private struct CheckMark: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.54))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.35, y: rect.minY + rect.height * 0.89))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.14))
        }
    }
}

/// The last page, when nothing is missing.
struct AllSetTick: View {
    @State private var ring = 0.0
    @State private var mark = 0.0
    @State private var halo = 0.0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Tone.accent.soft, .clear], center: .center, startRadius: 0, endRadius: 91)
                )
                .frame(width: 268, height: 268)
                .scaleEffect(0.4 + 0.6 * halo)
                .opacity(halo)
            Circle()
                .trim(to: ring)
                .stroke(Tone.success.color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 108, height: 108)
            CheckMark()
                .trim(to: mark)
                .stroke(
                    Tone.success.color, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 45, height: 45)
        }
        .frame(width: 128, height: 128)
        .onAppear {
            guard !reducesMotion else {
                (ring, mark, halo) = (1, 1, 1)
                return
            }
            withAnimation(.easeOut(duration: 0.6)) { ring = 1 }
            withAnimation(.easeOut(duration: 0.34).delay(0.5)) { mark = 1 }
            withAnimation(.easeOut(duration: 1.4)) { halo = 1 }
        }
    }
}

/// The round picture that most pages share, with rings around it like sound.
struct Disc<Content: View>: View {
    /// The rings move.
    var isAlive = false
    @ViewBuilder let content: Content

    var body: some View {
        Circle()
            .fill(EzraTheme.card)
            .frame(width: 148, height: 148)
            .overlay { content }
            .background { DiscRing(outset: 22, isAlive: isAlive) }
            .background { DiscRing(outset: 46, isAlive: isAlive).opacity(0.55) }
            .padding(46)
    }
}

private struct DiscRing: View {
    let outset: CGFloat
    let isAlive: Bool
    @State private var isWide = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        Circle()
            .stroke(EzraTheme.hairline, lineWidth: 1.5)
            .padding(-outset)
            .scaleEffect(!isAlive || reducesMotion ? 1 : isWide ? 1.03 : 0.94)
            .opacity(!isAlive || reducesMotion ? 1 : isWide ? 1 : 0.55)
            .onAppear {
                guard isAlive, !reducesMotion else { return }
                withAnimation(.easeInOut(duration: 1.3).repeatForever().delay(outset == 22 ? 0 : 0.35)) {
                    isWide = true
                }
            }
    }
}

/// Speech, as seven bars that sway.
struct VoiceBars: View {
    private static let heights: [CGFloat] = [0.3, 0.55, 0.85, 0.48, 1, 0.66, 0.92]
    @State private var isHigh = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Self.heights.indices, id: \.self) { index in
                Capsule()
                    .fill(EzraTheme.text)
                    .frame(width: 5, height: 62 * Self.heights[index])
                    .scaleEffect(y: isHigh || reducesMotion ? 1 : 0.72)
                    .animation(
                        reducesMotion
                            ? nil : .easeInOut(duration: 1.6).repeatForever().delay(Double(index) * 0.23),
                        value: isHigh)
            }
        }
        .frame(height: 62)
        .onAppear { isHigh = true }
    }
}
