import SwiftUI

struct CompactNotchView: View {
    let track: NowPlayingTrack
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            // Left ear: compact album art thumbnail.
            artworkThumbnail
                .frame(width: NotchGeometry.compactEarWidth, height: notchHeight, alignment: .center)

            // Center space sitting behind the physical camera notch.
            Spacer(minLength: 0)
                .frame(width: notchWidth, height: notchHeight)

            // Right ear: live audio spectrum bars.
            AudioVisualizerView(
                isPlaying: track.isPlaying,
                accent: track.accent,
                barCount: 4,
                maxHeight: min(14, max(10, notchHeight - 18)),
                barWidth: 2.5,
                spacing: 2.0
            )
            .frame(width: NotchGeometry.compactEarWidth, height: notchHeight, alignment: .center)
        }
        .padding(.horizontal, NotchGeometry.compactShoulderInset)
        .frame(height: notchHeight)
    }

    @ViewBuilder
    private var artworkThumbnail: some View {
        let artSize = min(20, max(16, notchHeight - 14))
        Group {
            if let nsImage = track.artwork {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.black
                    Image(systemName: "music.note")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
        }
        .frame(width: artSize, height: artSize)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        )
    }
}
