import SwiftUI

struct AudioVisualizerView: View {
    let isPlaying: Bool
    let accent: Color
    var barCount: Int = 4
    var maxHeight: CGFloat = 14
    var barWidth: CGFloat = 2.5
    var spacing: CGFloat = 2.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let playing = isPlaying && !reduceMotion
        TimelineView(.animation(paused: !playing)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: spacing) {
                ForEach(0..<barCount, id: \.self) { index in
                    let height = barHeight(for: index, time: time)
                    Capsule(style: .continuous)
                        .fill(isPlaying ? accent : Color.white.opacity(0.45))
                        .frame(width: barWidth, height: height)
                }
            }
            .frame(height: maxHeight, alignment: .center)
        }
        .animation(.easeOut(duration: 0.2), value: isPlaying)
    }

    private func barHeight(for index: Int, time: TimeInterval) -> CGFloat {
        guard isPlaying else { return 3.0 }
        if reduceMotion {
            let staticPattern: [CGFloat] = [0.55, 0.9, 0.65, 0.45]
            let factor = staticPattern[index % staticPattern.count]
            return max(3.0, maxHeight * factor)
        }
        let phase = Double(index) * 1.37
        let waveA = sin(time * 5.2 + phase)
        let waveB = sin(time * 3.1 - phase * 0.7) * 0.5
        let normalized = min(max((waveA + waveB + 1.5) / 3.0, 0.12), 1.0)
        return 3.0 + (maxHeight - 3.0) * CGFloat(normalized)
    }
}
