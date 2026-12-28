import SwiftUI

/// The settings popup that hangs below the open island.
struct SettingsView: View {
    let update: Updater.Status
    @Binding var opensAtLogin: Bool
    let loginWasRefused: Bool
    @Binding var staysOpen: Bool
    @Binding var showsDemo: Bool
    let needsAccessibility: Bool
    let browsersToSetUp: [BrowserKind]
    let installUpdate: () -> Void
    let openDownloadPage: () -> Void
    let allowAccessibility: () -> Void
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
            toggle("Show a demo track", isOn: $showsDemo)

            if needsAccessibility {
                HStack(spacing: 12) {
                    label(
                        "Play and pause in browsers",
                        detail: "Needs Accessibility access. If NotchIsland is already on there, remove it and add it again."
                    )
                    Spacer(minLength: 0)
                    pillButton("Allow…", action: allowAccessibility)
                }
            }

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
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .overlay(Capsule(style: .continuous).strokeBorder(.white.opacity(0.24), lineWidth: 0.75))
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.94))
    }
}
