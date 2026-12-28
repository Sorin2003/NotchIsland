import SwiftUI

struct ExpandedNotchView: View {
    let viewModel: NotchViewModel
    let isPinned: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isScrubbing = false
    @State private var scrubFraction: Double = 0
    @State private var isHoveringScrubber = false

    private var service: NowPlayingService { viewModel.mediaService }

    var body: some View {
        VStack(spacing: 0) {
            // The strip beside the physical notch; a label fills it on displays without one.
            header
                .frame(height: viewModel.geometry.notchHeight)

            ZStack(alignment: .top) {
                switch viewModel.page {
                case .nowPlaying:
                    playerPage
                        .transition(pageTransition(from: .leading))
                case .calendar:
                    CalendarPageView(service: viewModel.calendar)
                        .padding(.leading, Self.arrowMargin)
                        .padding(.trailing, 26)
                        .padding(.top, 8)
                        .padding(.bottom, 14)
                        .overlay(alignment: .leading) { pageArrow(to: .nowPlaying) }
                        .transition(pageTransition(from: .trailing))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var playerPage: some View {
        let hasCalendar = viewModel.calendar.isEnabled
        return Group {
            if let track = service.track {
                nowPlayingContent(track: track)
            } else {
                emptyStateContent
            }
        }
        .padding(.leading, 26)
        .padding(.trailing, hasCalendar ? Self.arrowMargin : 26)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .trailing) {
            if hasCalendar { pageArrow(to: .calendar) }
        }
    }

    // MARK: - Pages

    /// Leaves room for an arrow between the content and the straight side of the island.
    private static let arrowMargin: CGFloat = 36

    private func pageArrow(to page: NotchPage) -> some View {
        let isForward = page == .calendar
        return Button {
            viewModel.showPage(page)
        } label: {
            Image(systemName: isForward ? "chevron.right" : "chevron.left")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: Self.arrowMargin - NotchGeometry.expandedShoulder, height: 64)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileScaleButtonStyle())
        .padding(isForward ? .trailing : .leading, NotchGeometry.expandedShoulder)
        .help(isForward ? "Calendar" : "Now Playing")
        .accessibilityLabel(isForward ? "Show the calendar" : "Show the player")
    }

    private func pageTransition(from edge: Edge) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: edge))
    }

    private var header: some View {
        HStack(spacing: 6) {
            if !viewModel.geometry.hasHardwareNotch {
                Text(viewModel.page == .calendar ? "Calendar" : "Now Playing")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Spacer()
            if isPinned && (!viewModel.geometry.hasHardwareNotch || viewModel.page == .calendar) {
                pinBadge
            }
            settingsButton
        }
        .padding(.leading, 22)
        .padding(.trailing, 20)
    }

    private var hasUpdate: Bool { viewModel.updater.status != .upToDate }

    private var settingsButton: some View {
        Button {
            viewModel.setShowingSettings(!viewModel.isShowingSettings)
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(viewModel.isShowingSettings ? 1 : 0.62))
                .frame(width: 26, height: 26)
                .overlay(alignment: .topTrailing) {
                    if hasUpdate {
                        Circle()
                            .fill(.pink)
                            .frame(width: 7, height: 7)
                            .offset(x: -3, y: 3)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileScaleButtonStyle())
        .help(hasUpdate ? "Settings: an update is available" : "Settings")
        .accessibilityLabel(hasUpdate ? "Settings, an update is available" : "Settings")
    }

    private func nowPlayingContent(track: NowPlayingTrack) -> some View {
        VStack(spacing: 12) {
            // Track details row.
            HStack(alignment: .center, spacing: 14) {
                Button {
                    service.openSourceApp()
                } label: {
                    artworkView(track: track)
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.96))
                .help("Open \(track.source.displayName)")

                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if !track.subtitle.isEmpty {
                        Text(track.subtitle)
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    HStack(spacing: 5) {
                        Image(systemName: track.source.symbolName)
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(track.source.displayName)
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.42))
                    .padding(.top, 2)
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 10) {
                    AudioVisualizerView(
                        isPlaying: track.isPlaying,
                        accent: track.accent,
                        barCount: 4,
                        maxHeight: 16,
                        barWidth: 2.5,
                        spacing: 2.2
                    )

                    if isPinned && viewModel.geometry.hasHardwareNotch {
                        pinBadge
                    }
                }
            }

            // Progress scrubber + timestamps (or clean status bar when duration is unavailable).
            if track.duration > 0 {
                TimelineView(.periodic(from: .now, by: track.isPlaying ? 0.5 : 60.0)) { context in
                    let elapsed = isScrubbing
                        ? scrubFraction * track.duration
                        : track.currentPosition(at: context.date)
                    let fraction = min(max(elapsed / track.duration, 0), 1)

                    VStack(spacing: 5) {
                        scrubberBar(fraction: fraction, duration: track.duration, accent: track.accent)

                        HStack {
                            Text(TimeFormatting.string(seconds: elapsed))
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.55))

                            Spacer()

                            transportControls(track: track)

                            Spacer()

                            Text(TimeFormatting.remainingString(elapsed: elapsed, duration: track.duration))
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                }
            } else {
                VStack(spacing: 5) {
                    Rectangle()
                        .fill(Color.white.opacity(0.10))
                        .frame(height: 1)
                        .frame(height: 12)

                    HStack {
                        Text(track.isPlaying ? "Playing" : "Paused")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.50))

                        Spacer()

                        transportControls(track: track)

                        Spacer()

                        Button {
                            service.openSourceApp()
                        } label: {
                            HStack(spacing: 3) {
                                Text("Open")
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 8.5, weight: .semibold))
                            }
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                        }
                        .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.94))
                        .help("Focus \(track.source.displayName)")
                    }
                }
            }
        }
    }

    private func artworkView(track: NowPlayingTrack) -> some View {
        let scale: CGFloat = track.isPlaying ? 1.0 : 0.93
        return Group {
            if let nsImage = track.artwork {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.black
                    Image(systemName: "music.note")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
        }
        .frame(width: 60, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
        )
        .scaleEffect(scale)
        .animation(
            reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.78),
            value: track.isPlaying
        )
    }

    private func scrubberBar(fraction: Double, duration: Double, accent: Color) -> some View {
        let barHeight: CGFloat = (isScrubbing || isHoveringScrubber) ? 6 : 4
        return GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let fillWidth = max(0, min(width, width * CGFloat(fraction)))

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.10))
                    .frame(height: barHeight)

                Capsule(style: .continuous)
                    .fill(isScrubbing ? Color.white : accent)
                    .frame(width: fillWidth, height: barHeight)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    isHoveringScrubber = hovering
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0 else { return }
                        isScrubbing = true
                        scrubFraction = min(max(Double(value.location.x / width), 0), 1)
                    }
                    .onEnded { value in
                        guard duration > 0 else {
                            isScrubbing = false
                            return
                        }
                        let finalFraction = min(max(Double(value.location.x / width), 0), 1)
                        isScrubbing = false
                        service.seek(to: finalFraction * duration)
                    }
            )
        }
        .frame(height: 12)
        .animation(.easeOut(duration: 0.14), value: isScrubbing)
    }

    private func transportControls(track: NowPlayingTrack) -> some View {
        HStack(spacing: 22) {
            Button {
                service.previousTrack()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(TactileScaleButtonStyle())
            .accessibilityLabel("Previous track")

            Button {
                service.togglePlayPause()
            } label: {
                Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 28)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(TactileScaleButtonStyle())
            .accessibilityLabel(track.isPlaying ? "Pause" : "Play")

            Button {
                service.nextTrack()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(TactileScaleButtonStyle())
            .accessibilityLabel("Next track")
        }
    }

    private var pinBadge: some View {
        Button {
            viewModel.setPinned(false)
        } label: {
            Image(systemName: "pin.fill")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
                .frame(width: 18, height: 18)
                .background(Color.black, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                )
        }
        .buttonStyle(TactileScaleButtonStyle())
        .help("Unpin (Esc)")
        .accessibilityLabel("Unpin")
    }

    private var emptyStateContent: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black)
                    .frame(width: 52, height: 52)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
                    )
                Image(systemName: "music.note")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Nothing playing")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Text("Play music or a video in your browser")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.white.opacity(0.48))
            }

            Spacer(minLength: 8)

            Button {
                viewModel.musicApp.open()
            } label: {
                Text("Open \(viewModel.musicApp.current?.name ?? "Music")")
                    .lineLimit(1)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                    )
            }
            .buttonStyle(TactileScaleButtonStyle())
        }
        .padding(.top, 16)
    }
}

struct TactileScaleButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? 0.78 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
