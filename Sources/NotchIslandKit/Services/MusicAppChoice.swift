import AppKit
import Observation
import UniformTypeIdentifiers

/// An installed app that the empty player can open.
nonisolated struct MusicApp: Hashable, Sendable {
    let bundleIdentifier: String
    let name: String
}

/// Which app the empty player opens: Apple Music, Spotify or any other app on this Mac.
@Observable
final class MusicAppChoice {
    static let key = "musicApp"
    static let suggested = ["com.apple.Music", "com.spotify.client"]

    /// The suggested apps that are installed, and the picked one when it is something else.
    private(set) var options: [MusicApp] = []
    private var picked: String?

    private let defaults: UserDefaults
    private let find: @MainActor (String) -> MusicApp?

    init(defaults: UserDefaults = .standard, find: @escaping @MainActor (String) -> MusicApp? = MusicAppChoice.installedApp) {
        self.defaults = defaults
        self.find = find
        picked = defaults.string(forKey: Self.key)
        refresh()
    }

    /// The first option while the picked app is missing. The choice is kept, in case the app returns.
    var current: MusicApp? {
        options.first { $0.bundleIdentifier == picked } ?? options.first
    }

    func refresh() {
        var identifiers = Self.suggested
        if let picked, !identifiers.contains(picked) { identifiers.append(picked) }
        options = identifiers.compactMap(find)
    }

    func pick(_ bundleIdentifier: String) {
        picked = bundleIdentifier
        defaults.set(bundleIdentifier, forKey: Self.key)
        refresh()
    }

    /// Lets the person pick any app in a file window.
    func chooseOther() {
        let panel = NSOpenPanel()
        panel.message = "Choose the app to open when nothing is playing"
        panel.prompt = "Choose"
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            guard let identifier = Bundle(url: url)?.bundleIdentifier else {
                NSSound.beep()
                return
            }
            self?.pick(identifier)
        }
    }

    func open() {
        guard let current,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: current.bundleIdentifier)
        else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private static func installedApp(_ bundleIdentifier: String) -> MusicApp? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        return MusicApp(
            bundleIdentifier: bundleIdentifier,
            name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        )
    }
}
