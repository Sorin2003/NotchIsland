import SwiftUI

struct NotchRootView: View {
    let viewModel: NotchViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let presentation = viewModel.presentation
        let size = viewModel.currentSize
        let hasMedia = viewModel.mediaService.track != nil
        let shape = NotchShape(
            topCornerRadius: viewModel.topCornerRadius,
            bottomCornerRadius: viewModel.bottomCornerRadius
        )

        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                shape
                    .fill(Color.black)

                // Content clipped smoothly to the morphing notch silhouette.
                ZStack(alignment: .top) {
                    if case .compact = presentation, let track = viewModel.mediaService.track {
                        CompactNotchView(
                            track: track,
                            notchWidth: viewModel.geometry.notchWidth,
                            notchHeight: viewModel.geometry.notchHeight
                        )
                        .transition(contentTransition)
                    } else if case .expanded(let pinned) = presentation {
                        ExpandedNotchView(viewModel: viewModel, isPinned: pinned)
                            .transition(contentTransition)
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(shape)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .shadow(
                color: Color.black.opacity(presentation.isExpanded ? 0.42 : 0.0),
                radius: presentation.isExpanded ? 20 : 0,
                x: 0,
                y: presentation.isExpanded ? 8 : 0
            )
            .contentShape(shape)
            .onTapGesture {
                viewModel.handleIslandClick()
            }
            .opacity(shouldShowShell(for: presentation) ? 1.0 : 0.0)
            .animation(
                NotchViewModel.mediaChangeAnimation(
                    hasMedia: hasMedia,
                    isExpanded: presentation.isExpanded,
                    reduceMotion: reduceMotion
                ),
                value: hasMedia
            )

            if viewModel.isShowingSettings {
                settingsPopup
                    .transition(settingsTransition)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: reduceMotion, initial: true) { _, newValue in
            viewModel.reduceMotion = newValue
        }
    }

    /// Placed where `NotchGeometry.settingsScreenRect(height:)` expects it.
    private var settingsPopup: some View {
        let island = viewModel.geometry.expandedSize(for: viewModel.page)
        let service = viewModel.mediaService
        return SettingsView(
            update: viewModel.updater.status,
            opensAtLogin: Binding(
                get: { viewModel.loginItem.isEnabled },
                set: { viewModel.loginItem.setEnabled($0) }
            ),
            loginWasRefused: viewModel.loginItem.wasRefused,
            staysOpen: Binding(
                get: { viewModel.isPinned },
                set: { viewModel.setPinned($0) }
            ),
            musicApps: viewModel.musicApp.options,
            musicApp: Binding(
                get: { viewModel.musicApp.current },
                set: { if let app = $0 { viewModel.musicApp.pick(app.bundleIdentifier) } }
            ),
            chooseOtherMusicApp: { viewModel.musicApp.chooseOther() },
            showsCalendar: Binding(
                get: { viewModel.calendar.isEnabled },
                set: { viewModel.setShowsCalendar($0) }
            ),
            calendarWasRefused: viewModel.calendar.isEnabled && viewModel.calendar.access == .denied,
            browsersToSetUp: BrowserKind.allCases.filter { service.browserSetupNeeded.contains($0) },
            installUpdate: { viewModel.updater.install() },
            openDownloadPage: { viewModel.updater.openDownloadPage() },
            quit: { NSApp.terminate(nil) }
        )
        .shadow(color: .black.opacity(0.42), radius: 20, x: 0, y: 8)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewModel.settingsHeight = $0 }
        .frame(width: island.width - NotchGeometry.expandedShoulder * 2, alignment: .trailing)
        .padding(.top, island.height + NotchGeometry.settingsGap)
    }

    private var settingsTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing))
    }

    private func shouldShowShell(for presentation: NotchPresentation) -> Bool {
        if viewModel.geometry.hasHardwareNotch {
            return true
        }
        return presentation != .idle
    }

    private var contentTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.96, anchor: .top)),
            removal: .opacity
                .combined(with: .scale(scale: 0.97, anchor: .top))
        )
    }
}
