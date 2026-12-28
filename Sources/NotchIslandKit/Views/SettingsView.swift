import SwiftUI

/// The settings popup that hangs below the open island.
struct SettingsView: View {
    let update: Updater.Status
    @Binding var opensAtLogin: Bool
    let loginWasRefused: Bool
    @Binding var staysOpen: Bool
    let musicApps: [MusicApp]
    @Binding var musicApp: MusicApp?
    let chooseOtherMusicApp: () -> Void
    @Binding var showsCalendar: Bool
    let calendarWasRefused: Bool
    let browsersToSetUp: [BrowserKind]
    let installUpdate: () -> Void
    let openDownloadPage: () -> Void
    let quit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if update != .upToDate {
                updateRow
                divider
            }

            toggle(
                "Open at login",
                detail: loginWasRefused
                    ? "macOS refused this copy. Open NotchIsland from the Applications folder and try again."
                    : nil,
                isOn: $opensAtLogin
            )
            toggle("Keep the island open", detail: "Until you click somewhere else", isOn: $staysOpen)
            toggle(
                "Calendar",
                detail: calendarWasRefused
                    ? "Give NotchIsland full access in System Settings › Privacy & Security › Calendars."
                    : "Your events, on a page to the right",
                isOn: $showsCalendar
            )
            musicAppRow

            if !browsersToSetUp.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    label("Progress bar for browser video", detail: "Optional. Turn this on in the browser:")
                    ForEach(browsersToSetUp, id: \.self) { kind in
                        if let hint = kind.setupHint {
                            Text(hint)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.72))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            divider

            HStack {
                Text(["NotchIsland", Updater.currentVersion].compactMap(\.self).joined(separator: " "))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                pillButton("Quit", action: quit)
                    .accessibilityLabel("Quit NotchIsland")
            }
        }
        .padding(16)
        .frame(width: NotchGeometry.settingsWidth)
        .background(.black, in: card)
        .overlay(card.strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("NotchIsland settings")
    }

    private var card: RoundedRectangle {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
    }

    private var divider: some View {
        Rectangle()
            .fill(.white.opacity(0.12))
            .frame(height: 1)
    }

    private var updateRow: some View {
        HStack(spacing: 12) {
            switch update {
            case .upToDate:
                EmptyView()
            case .available(let release):
                label("Version \(release.version) is available", detail: "Installs it and reopens NotchIsland")
                Spacer(minLength: 0)
                pillButton("Update", action: installUpdate)
            case .installing(let release):
                label("Updating to \(release.version)…", detail: "NotchIsland reopens when it is done")
                Spacer(minLength: 0)
                ProgressView()
                    .controlSize(.small)
            case .failed(let release):
                label("Version \(release.version) is available", detail: "Could not install it from here")
                Spacer(minLength: 0)
                pillButton("Download", action: openDownloadPage)
            }
        }
    }

    private var musicAppRow: some View {
        HStack(spacing: 12) {
            label("Music app", detail: "When nothing is playing")
            Spacer(minLength: 0)
            Menu {
                ForEach(musicApps, id: \.self) { app in
                    Toggle(app.name, isOn: Binding(get: { musicApp == app }, set: { _ in musicApp = app }))
                }
                Divider()
                Button("Other App…", action: chooseOtherMusicApp)
            } label: {
                HStack(spacing: 5) {
                    Text(musicApp?.name ?? "Choose")
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .pill()
            }
            .menuStyle(.button)
            .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.94))
            .menuIndicator(.hidden)
            .accessibilityLabel("Music app")
            .accessibilityValue(musicApp?.name ?? "")
        }
    }

    private func label(_ title: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
            if let detail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func toggle(_ title: String, detail: String? = nil, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            label(title, detail: detail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    private func pillButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .pill()
        }
        .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.94))
    }
}

private extension View {
    /// The outlined capsule around a button's text.
    func pill() -> some View {
        font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .overlay(Capsule(style: .continuous).strokeBorder(.white.opacity(0.24), lineWidth: 0.75))
            .contentShape(Capsule(style: .continuous))
    }
}
