import SwiftUI

/// Moves only when audio arrives, so a dead microphone never looks alive.
struct WaveformView: View {
    let levels: [Float]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                ProgressView(value: levels.last ?? 0).frame(maxHeight: .infinity)
            } else {
                Canvas { context, size in
                    let middle = levels.count / 2
                    let step = size.width / CGFloat(2 * middle + 1)
                    let width = step * 0.5
                    for index in -middle...middle {
                        // The newest in the middle, and lower towards the edges, as in the keyboard.
                        let level = CGFloat(levels[levels.count - 1 - abs(index)])
                        let fade = 1 - 0.75 * CGFloat(abs(index)) / CGFloat(middle)
                        let height = max(level * fade * size.height, width)
                        let bar = CGRect(
                            x: size.width / 2 + CGFloat(index) * step - width / 2,
                            y: (size.height - height) / 2, width: width, height: height)
                        context.fill(Path(roundedRect: bar, cornerRadius: width / 2), with: .style(.tint))
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Microphone level")
        .accessibilityValue(Text(Double(levels.last ?? 0), format: .percent.precision(.fractionLength(0))))
    }
}
