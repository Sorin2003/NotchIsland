import AppKit
import SwiftUI

nonisolated enum BrowserKind: String, CaseIterable, Equatable, Hashable, Sendable {
    case safari
    case chrome
    case opera
    case brave
    case edge

    var appName: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Google Chrome"
        case .opera: "Opera"
        case .brave: "Brave Browser"
        case .edge: "Microsoft Edge"
        }
    }

    var shortName: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Chrome"
        case .opera: "Opera"
        case .brave: "Brave"
        case .edge: "Edge"
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .safari: "com.apple.Safari"
        case .chrome: "com.google.Chrome"
        case .opera: "com.operasoftware.Opera"
        case .brave: "com.brave.Browser"
        case .edge: "com.microsoft.edgemac"
        }
    }

    var isSafari: Bool {
        self == .safari
    }

    /// Opera ships with the "execute javascript" command removed from its scripting dictionary,
    /// and one unknown command stops the whole script from compiling.
    var supportsJavaScript: Bool {
        self != .opera
    }

    /// How to turn on JavaScript access, or nil when the browser has no such setting.
    var setupHint: String? {
        switch self {
        case .safari:
            "Safari: Settings › Advanced › Show features for web developers, then Develop › Allow JavaScript from Apple Events"
        case .opera:
            nil
        case .chrome, .brave, .edge:
            "\(appName): View › Developer › Allow JavaScript from Apple Events"
        }
    }
}

enum MediaSource: Equatable, Sendable {
    case music
    case spotify
    case browser(BrowserKind)
    /// Any other app that macOS says is playing.
    case app(bundleIdentifier: String, name: String)
    case demo

    var displayName: String {
        switch self {
        case .music: "Apple Music"
        case .spotify: "Spotify"
        case .browser(let kind): kind.shortName
        case .app(_, let name): name
        case .demo: "Demo"
        }
    }

    var bundleIdentifier: String? {
        switch self {
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        case .browser(let kind): kind.bundleIdentifier
        case .app(let bundleIdentifier, _): bundleIdentifier
        case .demo: nil
        }
    }

    var symbolName: String {
        switch self {
        case .music: "music.note"
        case .spotify: "dot.radiowaves.left.and.right"
        case .browser(let kind): kind.isSafari ? "safari" : "globe"
        case .app: "play.circle"
        case .demo: "waveform"
        }
    }

    var browserKind: BrowserKind? {
        if case .browser(let kind) = self { return kind }
        return nil
    }
}

struct NowPlayingTrack: Equatable {
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var isPlaying: Bool
    var source: MediaSource
    var artwork: NSImage?
    var accent: Color
    var positionTimestamp: Date
    /// How fast the position moves, such as 2 for a video at double speed.
    var rate: Double = 1

    var subtitle: String {
        if artist.isEmpty && album.isEmpty {
            return ""
        } else if album.isEmpty {
            return artist
        } else if artist.isEmpty {
            return album
        }
        return "\(artist) · \(album)"
    }

    func currentPosition(at date: Date) -> Double {
        let elapsed = isPlaying ? date.timeIntervalSince(positionTimestamp) * rate : 0
        let raw = position + elapsed
        if duration > 0 {
            return min(max(raw, 0), duration)
        }
        return max(raw, 0)
    }
}
