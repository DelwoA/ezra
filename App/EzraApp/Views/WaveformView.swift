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
                    let step = size.width / CGFloat(levels.count)
                    let width = step * 0.55
                    for (index, level) in levels.enumerated() {
                        let height = max(CGFloat(level) * size.height, width)
                        let bar = CGRect(
                            x: CGFloat(index) * step + (step - width) / 2, y: (size.height - height) / 2,
                            width: width, height: height)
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
