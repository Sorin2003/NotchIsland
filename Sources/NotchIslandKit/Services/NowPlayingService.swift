import AppKit
import Foundation
import Observation
import os
import SwiftUI

@Observable
final class NowPlayingService {
    var track: NowPlayingTrack? {
        didSet {
            guard track?.source != oldValue?.source || track?.isPlaying != oldValue?.isPlaying else { return }
            // Never log titles: they would reveal what the user is watching or listening to.
            let source = track?.source.displayName ?? "nothing"
            let playing = track?.isPlaying ?? false
            logger.debug("Showing \(source, privacy: .public), playing=\(playing), javascript=\(self.currentBrowserHasJS)")
        }
    }
    var isDemoEnabled = false
    var currentBrowserTab: BrowserTabLocator?
    var browserSetupNeeded: Set<BrowserKind> = []
    private(set) var currentBrowserHasJS = false

    private let logger = Logger(subsystem: "com.sorin.NotchIsland", category: "NowPlaying")
    private var musicObserver: NSObjectProtocol?
    private var spotifyObserver: NSObjectProtocol?
    private var artworkTask: Task<Void, Never>?
    private var oEmbedTask: Task<Void, Never>?
    private var browserPollTask: Task<Void, Never>?
    private var browserDenied: Set<BrowserKind> = []
    private var manualOverride: ManualPlaybackOverride?
    private var oEmbedCache: [String: YouTubeOEmbed] = [:]
    private var isScanning = false
    private var lastRunningKinds: Set<BrowserKind> = []
    private var lastArtworkKey: String?

    private let systemPlayer: SystemPlayer
    private let reader: NowPlayingReader
    /// What macOS says is playing, and when it said so.
    private var systemTrack: (track: SystemTrack, receivedAt: Date)?
    private var systemUpdates = 0
    private var clearTask: Task<Void, Never>?
    /// True while macOS refuses to say what plays, so each player and browser is asked instead.
    private(set) var asksApps = false
    /// Called for play when there is nothing that could play.
    var openMusicApp: () -> Void = {}

    private let askApps: (NowPlayingService) -> Void

    init(
        systemPlayer: SystemPlayer = .shared,
        reader: NowPlayingReader = NowPlayingReader(),
        askApps: @escaping (NowPlayingService) -> Void = { $0.startAskingApps() }
    ) {
        self.systemPlayer = systemPlayer
        self.reader = reader
        self.askApps = askApps
    }

    func start() {
        guard !isDemoEnabled else { return }
        reader.onChange = { [weak self] in self?.update(to: $0) }
        reader.start()
    }

    func tearDown() {
        reader.stop()
        clearTask?.cancel()
        clearTask = nil
        stopAskingApps()
    }

    // MARK: - Control Center

    func update(to state: SystemPlayerState) {
        guard !isDemoEnabled else { return }
        systemUpdates += 1
        switch state {
        case .track(let new):
            clearTask?.cancel()
            clearTask = nil
            if asksApps {
                asksApps = false
                stopAskingApps()
            }
            systemTrack = (new, Date())
            showSystemTrack()
        case .nothing:
            guard systemTrack != nil, clearTask == nil else { return }
            // Browsers have no player for a moment between two videos.
            clearTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.clearSystemTrack()
            }
        case .refused:
            guard !asksApps else { return }
            logger.notice("macOS does not say what is playing; asking each player and browser")
            clearSystemTrack()
            asksApps = true
            askApps(self)
        }
    }

    private func clearSystemTrack() {
        clearTask?.cancel()
        clearTask = nil
        guard systemTrack != nil else { return }
        systemTrack = nil
        track = nil
    }

    private func showSystemTrack() {
        guard let (new, receivedAt) = systemTrack else { return }
        let source = Self.source(of: new)
        let title = new.title.isEmpty ? source.displayName : new.title
        let isSame = track?.source == source && track?.title == title && track?.artist == new.artist
        var artwork = isSame ? track?.artwork : nil
        var accent = isSame ? track?.accent ?? .white : .white
        if let data = new.artwork, let image = NSImage(data: data) {
            artwork = image
            accent = ArtworkColorExtractor.extractAccent(from: image)
        }
        track = NowPlayingTrack(
            title: title,
            artist: new.artist,
            album: new.album,
            duration: new.duration,
            position: new.position,
            isPlaying: new.isPlaying,
            source: source,
            artwork: artwork,
            accent: accent,
            positionTimestamp: receivedAt,
            rate: new.rate > 0 ? new.rate : 1
        )
    }

    static func source(of track: SystemTrack) -> MediaSource {
        let identifier = track.parentApp.isEmpty ? track.app : track.parentApp
        switch identifier {
        case "com.apple.Music": return .music
        case "com.spotify.client": return .spotify
        default:
            if let kind = BrowserKind.allCases.first(where: { $0.bundleIdentifier == identifier }) {
                return .browser(kind)
            }
            let name = MusicApp.installed(identifier)?.name ?? track.appName
            return .app(bundleIdentifier: identifier, name: name.isEmpty ? "Unknown app" : name)
        }
    }

    /// The island reacts at once. A player may ignore a command, and then nothing would correct it.
    private func correctIfIgnored() {
        let updates = systemUpdates
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.systemUpdates == updates else { return }
            self.showSystemTrack()
        }
    }

    // MARK: - Asking the apps

    private func startAskingApps() {
        registerObservers()
        pollRunningPlayers()
        startBrowserPolling()
    }

    private func stopAskingApps() {
        let center = DistributedNotificationCenter.default()
        if let musicObserver { center.removeObserver(musicObserver) }
        if let spotifyObserver { center.removeObserver(spotifyObserver) }
        musicObserver = nil
        spotifyObserver = nil
        artworkTask?.cancel()
        artworkTask = nil
        oEmbedTask?.cancel()
        oEmbedTask = nil
        browserPollTask?.cancel()
        browserPollTask = nil
        browserSetupNeeded = []
        currentBrowserTab = nil
        currentBrowserHasJS = false
        manualOverride = nil
    }

    // MARK: - Demo

    func setDemo(_ enabled: Bool) {
        isDemoEnabled = enabled
        if enabled {
            artworkTask?.cancel()
            oEmbedTask?.cancel()
            currentBrowserTab = nil
            currentBrowserHasJS = false
            manualOverride = nil
            lastArtworkKey = "demo"
            let artwork = makeDemoArtwork()
            let accent = ArtworkColorExtractor.extractAccent(from: artwork)
            track = NowPlayingTrack(
                title: "Midnight City",
                artist: "M83",
                album: "Hurry Up, We're Dreaming",
                duration: 243,
                position: 86,
                isPlaying: true,
                source: .demo,
                artwork: artwork,
                accent: accent,
                positionTimestamp: Date()
            )
        } else {
            if track?.source == .demo {
                track = nil
                lastArtworkKey = nil
            }
            if asksApps { pollRunningPlayers() } else { showSystemTrack() }
        }
    }

    // MARK: - Controls

    func togglePlayPause() {
        guard var current = track else { return }
        if current.source == .demo {
            let pos = current.currentPosition(at: Date())
            current.position = pos
            current.positionTimestamp = Date()
            current.isPlaying.toggle()
            track = current
            return
        }

        if systemTrack != nil {
            Task { await togglePlayPauseInControlCenter() }
            return
        }

        if case .browser = current.source, let locator = currentBrowserTab {
            if currentBrowserHasJS {
                Task {
                    _ = await ScriptRunner.run(BrowserMedia.tabScript(for: locator, action: .togglePlayPause))
                }
                current.position = current.currentPosition(at: Date())
                current.positionTimestamp = Date()
                current.isPlaying.toggle()
                track = current
            } else {
                Task { await togglePlayPause(inTab: locator) }
            }
            return
        }

        guard let appName = appleScriptAppName(for: current.source) else { return }
        guard isAppRunning(for: current.source) else {
            openMusicApp()
            return
        }
        runAppleScript("tell application \"\(appName)\" to playpause")

        // Optimistically update state so UI responds immediately.
        current.position = current.currentPosition(at: Date())
        current.positionTimestamp = Date()
        current.isPlaying.toggle()
        track = current
    }

    private func togglePlayPauseInControlCenter() async {
        let hasPlayer = await systemPlayer.exists()
        guard systemTrack != nil, var current = track else { return }
        guard hasPlayer || current.isPlaying else {
            openMusicApp()
            return
        }
        guard systemPlayer.send(current.isPlaying ? .pause : .play) else { return }
        let now = Date()
        current.position = current.currentPosition(at: now)
        current.positionTimestamp = now
        current.isPlaying.toggle()
        track = current
        correctIfIgnored()
    }

    /// Through macOS, for a browser tab that NotchIsland can see but not control.
    private func togglePlayPause(inTab locator: BrowserTabLocator) async {
        let hasPlayer = await systemPlayer.exists()
        guard isCurrentTab(locator), var current = track else { return }
        guard hasPlayer || current.isPlaying else {
            openMusicApp()
            return
        }
        guard systemPlayer.send(current.isPlaying ? .pause : .play) else { return }
        let now = Date()
        current.position = current.currentPosition(at: now)
        current.positionTimestamp = now
        current.isPlaying.toggle()
        manualOverride = ManualPlaybackOverride(
            locator: locator,
            expectedPlaying: current.isPlaying,
            expiresAt: now.addingTimeInterval(6.0)
        )
        track = current
    }

    /// Skips only when something plays: macOS may open Apple Music for a command nobody can take.
    private func sendIfPlayerExists(_ command: MediaCommand) {
        Task {
            guard await systemPlayer.exists() else { return }
            _ = systemPlayer.send(command)
        }
    }

    func nextTrack() {
        guard let current = track else { return }
        if current.source == .demo {
            var next = current
            next.position = 0
            next.positionTimestamp = Date()
            next.title = current.title == "Midnight City" ? "Wait" : "Midnight City"
            next.duration = current.title == "Midnight City" ? 343 : 243
            track = next
            return
        }
        if systemTrack != nil {
            sendIfPlayerExists(.next)
            return
        }
        if case .browser = current.source, let locator = currentBrowserTab {
            if currentBrowserHasJS {
                Task {
                    _ = await ScriptRunner.run(BrowserMedia.tabScript(for: locator, action: .next))
                }
            } else {
                manualOverride = nil
                sendIfPlayerExists(.next)
            }
            return
        }
        guard let appName = appleScriptAppName(for: current.source),
              isAppRunning(for: current.source) else { return }
        runAppleScript("tell application \"\(appName)\" to next track")
    }

    func previousTrack() {
        guard var current = track else { return }
        if current.source == .demo {
            current.position = 0
            current.positionTimestamp = Date()
            track = current
            return
        }
        if systemTrack != nil {
            sendIfPlayerExists(.previous)
            return
        }
        if case .browser = current.source, let locator = currentBrowserTab {
            if currentBrowserHasJS {
                Task {
                    _ = await ScriptRunner.run(BrowserMedia.tabScript(for: locator, action: .previous))
                }
                current.position = 0
                current.positionTimestamp = Date()
                track = current
            } else {
                manualOverride = nil
                sendIfPlayerExists(.previous)
            }
            return
        }
        guard let appName = appleScriptAppName(for: current.source),
              isAppRunning(for: current.source) else { return }
        runAppleScript("tell application \"\(appName)\" to previous track")
    }

    func seek(to seconds: Double) {
        guard var current = track else { return }
        let clamped = current.duration > 0 ? min(max(seconds, 0), current.duration) : max(seconds, 0)
        current.position = clamped
        current.positionTimestamp = Date()
        track = current

        if current.source == .demo { return }
        if systemTrack != nil {
            systemPlayer.seek(clamped)
            correctIfIgnored()
            return
        }
        if case .browser = current.source, let locator = currentBrowserTab {
            guard currentBrowserHasJS, current.duration > 0 else { return }
            Task {
                _ = await ScriptRunner.run(BrowserMedia.tabScript(for: locator, action: .seek(seconds: clamped)))
            }
            return
        }
        guard let appName = appleScriptAppName(for: current.source),
              isAppRunning(for: current.source) else { return }
        runAppleScript("tell application \"\(appName)\" to set player position to \(clamped)")
    }

    func openSourceApp() {
        if case .browser = track?.source, let locator = currentBrowserTab {
            Task {
                _ = await ScriptRunner.run(BrowserMedia.focusScript(for: locator))
            }
            return
        }
        if let track, case .browser(let kind) = track.source {
            Task { await showTab(of: kind, playing: track.title) }
        }
        guard let bundleID = track?.source.bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    /// Control Center does not say which tab plays, so this looks for it when the person wants to see it.
    private func showTab(of kind: BrowserKind, playing title: String) async {
        let output = await ScriptRunner.run(BrowserMedia.scanScript(for: kind))
        let result = BrowserMedia.parse(
            kind: kind, stdout: output.stdout, stderr: output.stderr, status: output.status,
            browserIsPlayingAudio: PowerAssertionDetector.activeMediaBrowsers().contains(kind)
        )
        guard case .scanned(let candidates, _) = result,
              let locator = BrowserMedia.tab(playing: title, among: candidates)
        else { return }
        _ = await ScriptRunner.run(BrowserMedia.focusScript(for: locator))
    }

    // MARK: - Observers

    private func registerObservers() {
        let center = DistributedNotificationCenter.default()

        musicObserver = center.addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            let state = info?["Player State"] as? String
            let title = info?["Name"] as? String
            let artist = info?["Artist"] as? String
            let album = info?["Album"] as? String
            let totalTimeMs = (info?["Total Time"] as? NSNumber)?.doubleValue
            MainActor.assumeIsolated {
                self?.handleMusicUpdate(
                    state: state,
                    title: title,
                    artist: artist,
                    album: album,
                    durationSeconds: (totalTimeMs ?? 0) / 1000.0
                )
            }
        }

        spotifyObserver = center.addObserver(
            forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            let state = info?["Player State"] as? String
            let title = info?["Name"] as? String
            let artist = info?["Artist"] as? String
            let album = info?["Album"] as? String
            let durationMs = (info?["Duration"] as? NSNumber)?.doubleValue
            let positionSec = (info?["Playback Position"] as? NSNumber)?.doubleValue
            MainActor.assumeIsolated {
                self?.handleSpotifyUpdate(
                    state: state,
                    title: title,
                    artist: artist,
                    album: album,
                    durationSeconds: (durationMs ?? 0) / 1000.0,
                    positionSeconds: positionSec
                )
            }
        }
    }

    private func handleMusicUpdate(
        state: String?,
        title: String?,
        artist: String?,
        album: String?,
        durationSeconds: Double
    ) {
        guard !isDemoEnabled else { return }
        guard let state else { return }
        if state == "Stopped" {
            if track?.source == .music {
                track = nil
                lastArtworkKey = nil
            }
            return
        }

        let isPlaying = state == "Playing"
        let resolvedTitle = title ?? ""
        guard !resolvedTitle.isEmpty else { return }
        guard Self.canShow(.music, isPlaying: isPlaying, over: track) else { return }
        let resolvedArtist = artist ?? ""
        let resolvedAlbum = album ?? ""

        let isSameTrack = track?.source == .music
            && track?.title == resolvedTitle
            && track?.artist == resolvedArtist

        let position = queryPlayerPosition(for: .music)
            ?? (isSameTrack ? track?.currentPosition(at: Date()) ?? 0 : 0)

        let artwork = isSameTrack ? track?.artwork : nil
        let accent = isSameTrack ? (track?.accent ?? .white) : .white

        currentBrowserTab = nil
        currentBrowserHasJS = false
        manualOverride = nil
        track = NowPlayingTrack(
            title: resolvedTitle,
            artist: resolvedArtist,
            album: resolvedAlbum,
            duration: durationSeconds,
            position: position,
            isPlaying: isPlaying,
            source: .music,
            artwork: artwork,
            accent: accent,
            positionTimestamp: Date()
        )

        let key = "music:\(resolvedTitle):\(resolvedArtist):\(resolvedAlbum)"
        if key != lastArtworkKey || artwork == nil {
            lastArtworkKey = key
            fetchMusicArtwork(expectedKey: key)
        }
    }

    private func handleSpotifyUpdate(
        state: String?,
        title: String?,
        artist: String?,
        album: String?,
        durationSeconds: Double,
        positionSeconds: Double?
    ) {
        guard !isDemoEnabled else { return }
        guard let state else { return }
        if state == "Stopped" {
            if track?.source == .spotify {
                track = nil
                lastArtworkKey = nil
            }
            return
        }

        let isPlaying = state == "Playing"
        let resolvedTitle = title ?? ""
        guard !resolvedTitle.isEmpty else { return }
        guard Self.canShow(.spotify, isPlaying: isPlaying, over: track) else { return }
        let resolvedArtist = artist ?? ""
        let resolvedAlbum = album ?? ""

        let isSameTrack = track?.source == .spotify
            && track?.title == resolvedTitle
            && track?.artist == resolvedArtist

        let position = positionSeconds
            ?? queryPlayerPosition(for: .spotify)
            ?? (isSameTrack ? track?.currentPosition(at: Date()) ?? 0 : 0)

        let artwork = isSameTrack ? track?.artwork : nil
        let accent = isSameTrack ? (track?.accent ?? .white) : .white

        currentBrowserTab = nil
        currentBrowserHasJS = false
        manualOverride = nil
        track = NowPlayingTrack(
            title: resolvedTitle,
            artist: resolvedArtist,
            album: resolvedAlbum,
            duration: durationSeconds,
            position: position,
            isPlaying: isPlaying,
            source: .spotify,
            artwork: artwork,
            accent: accent,
            positionTimestamp: Date()
        )

        let key = "spotify:\(resolvedTitle):\(resolvedArtist):\(resolvedAlbum)"
        if key != lastArtworkKey || artwork == nil {
            lastArtworkKey = key
            fetchSpotifyArtwork(expectedKey: key)
        }
    }

    // MARK: - Polling

    func pollRunningPlayers() {
        guard !isDemoEnabled else { return }
        let players: [(source: MediaSource, poll: () -> NowPlayingTrack?)] = [
            (.music, pollMusic),
            (.spotify, pollSpotify)
        ]
        let running = players.filter { isAppRunning(for: $0.source) }.map(\.poll)
        guard let found = Self.preferredTrack(polling: running) else { return }

        track = found
        let details = "\(found.title):\(found.artist):\(found.album)"
        if found.source == .music {
            lastArtworkKey = "music:\(details)"
            fetchMusicArtwork(expectedKey: "music:\(details)")
        } else {
            lastArtworkKey = "spotify:\(details)"
            fetchSpotifyArtwork(expectedKey: "spotify:\(details)")
        }
    }

    /// The first player that is actually playing; otherwise the first one that is paused.
    static func preferredTrack(polling players: [() -> NowPlayingTrack?]) -> NowPlayingTrack? {
        var paused: NowPlayingTrack?
        for poll in players {
            guard let candidate = poll() else { continue }
            if candidate.isPlaying { return candidate }
            paused = paused ?? candidate
        }
        return paused
    }

    /// A paused player must not take over from a different source that is still playing.
    static func canShow(_ source: MediaSource, isPlaying: Bool, over current: NowPlayingTrack?) -> Bool {
        guard let current, current.source != source else { return true }
        return isPlaying || !current.isPlaying
    }

    private func pollMusic() -> NowPlayingTrack? {
        let script = """
        tell application "Music"
            if player state is stopped then return ""
            set st to player state as string
            set t to name of current track
            set a to artist of current track
            set al to album of current track
            set d to duration of current track
            set p to player position
            return st & "|||" & t & "|||" & a & "|||" & al & "|||" & (d as string) & "|||" & (p as string)
        end tell
        """
        guard let output = runAppleScript(script)?.stringValue, !output.isEmpty else { return nil }
        return parseTrack(output, source: .music, durationDivisor: 1.0)
    }

    private func pollSpotify() -> NowPlayingTrack? {
        let script = """
        tell application "Spotify"
            if player state is stopped then return ""
            set st to player state as string
            set t to name of current track
            set a to artist of current track
            set al to album of current track
            set d to duration of current track
            set p to player position
            return st & "|||" & t & "|||" & a & "|||" & al & "|||" & (d as string) & "|||" & (p as string)
        end tell
        """
        guard let output = runAppleScript(script)?.stringValue, !output.isEmpty else { return nil }
        return parseTrack(output, source: .spotify, durationDivisor: 1000.0)
    }

    private func parseTrack(_ output: String, source: MediaSource, durationDivisor: Double) -> NowPlayingTrack? {
        let parts = output.components(separatedBy: "|||")
        guard parts.count >= 6 else { return nil }
        let state = parts[0].lowercased()
        guard state == "playing" || state == "paused" else { return nil }
        let title = parts[1]
        guard !title.isEmpty else { return nil }
        let artist = parts[2]
        let album = parts[3]
        let rawDuration = Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0
        let position = Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0

        return NowPlayingTrack(
            title: title,
            artist: artist,
            album: album,
            duration: rawDuration / durationDivisor,
            position: position,
            isPlaying: state == "playing",
            source: source,
            artwork: nil,
            accent: .white,
            positionTimestamp: Date()
        )
    }

    private func queryPlayerPosition(for source: MediaSource) -> Double? {
        guard isAppRunning(for: source), let appName = appleScriptAppName(for: source) else { return nil }
        let descriptor = runAppleScript("tell application \"\(appName)\" to return player position")
        return descriptor?.doubleValue
    }

    private func fetchMusicArtwork(expectedKey: String) {
        guard isAppRunning(for: .music) else { return }
        let script = """
        tell application "Music"
            if exists artwork 1 of current track then
                return raw data of artwork 1 of current track
            end if
        end tell
        """
        guard let data = runAppleScript(script)?.data, !data.isEmpty,
              let image = NSImage(data: data) else {
            return
        }
        applyArtwork(image, forKey: expectedKey)
    }

    private func startBrowserPolling() {
        browserPollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.scanBrowsers()
                do {
                    try await Task.sleep(for: .seconds(1.5))
                } catch {
                    return
                }
            }
        }
    }

    private func isCurrentTab(_ locator: BrowserTabLocator) -> Bool {
        currentBrowserTab?.isSameTab(as: locator) ?? false
    }

    func scanBrowsers() async {
        guard !isDemoEnabled, !isScanning else { return }
        isScanning = true
        defer { isScanning = false }

        let activeBrowsers = PowerAssertionDetector.activeMediaBrowsers()
        var allCandidates: [BrowserMediaCandidate] = []
        var runningKinds: Set<BrowserKind> = []

        for kind in BrowserKind.allCases {
            guard RunningApps.isRunning(bundleIdentifier: kind.bundleIdentifier) else { continue }
            runningKinds.insert(kind)

            guard !browserDenied.contains(kind) else { continue }

            let output = await ScriptRunner.run(BrowserMedia.scanScript(for: kind))
            guard !Task.isCancelled, !isDemoEnabled else { return }

            switch BrowserMedia.parse(
                kind: kind,
                stdout: output.stdout,
                stderr: output.stderr,
                status: output.status,
                browserIsPlayingAudio: activeBrowsers.contains(kind)
            ) {
            case .scanned(let items, let jsDisabled):
                if jsDisabled {
                    browserSetupNeeded.insert(kind)
                } else {
                    browserSetupNeeded.remove(kind)
                }
                allCandidates.append(contentsOf: items)
                logger.debug("Scanned \(kind.shortName, privacy: .public): media tabs=\(items.count), playing signal=\(activeBrowsers.contains(kind))")
            case .notPermitted:
                logger.notice("Not permitted to control \(kind.shortName, privacy: .public)")
                browserDenied.insert(kind)
                browserSetupNeeded.remove(kind)
            case .failed:
                logger.notice("Scan of \(kind.shortName, privacy: .public) failed: status=\(output.status), \(output.stderr.suffix(120), privacy: .public)")
            }
        }

        if runningKinds != lastRunningKinds {
            lastRunningKinds = runningKinds
            logger.info("Browsers running: \(runningKinds.map(\.shortName).sorted().joined(separator: ", "), privacy: .public)")
        }

        // Drop hints for browsers that have been quit.
        browserSetupNeeded = browserSetupNeeded.intersection(runningKinds)

        let chosen: BrowserMediaCandidate?
        if let preferred = allCandidates.first(where: { $0.payload.p && isCurrentTab($0.locator) }) {
            chosen = preferred
        } else if let playingActive = allCandidates.first(where: { $0.payload.p && $0.isActiveTab }) {
            chosen = playingActive
        } else if let playing = allCandidates.first(where: { $0.payload.p }) {
            chosen = playing
        } else if track?.source.browserKind != nil,
                  let pausedCurrent = allCandidates.first(where: { isCurrentTab($0.locator) }) {
            chosen = pausedCurrent
        } else {
            chosen = allCandidates.first(where: { $0.isActiveTab }) ?? allCandidates.first
        }

        guard let chosen else {
            if track?.source.browserKind != nil {
                track = nil
                currentBrowserTab = nil
                currentBrowserHasJS = false
                manualOverride = nil
                lastArtworkKey = nil
                pollRunningPlayers()
            }
            return
        }

        let canReplace: Bool
        if chosen.payload.p {
            canReplace = track == nil || track?.source.browserKind != nil || track?.isPlaying == false
        } else {
            canReplace = track == nil || track?.source.browserKind != nil
        }
        guard canReplace else { return }

        let now = Date()
        let payload = chosen.payload
        var effectivePlaying = payload.p
        if !chosen.hasJSControl, let override = manualOverride {
            if override.locator.isSameTab(as: chosen.locator) {
                let (resolved, keep) = override.resolve(reportedPlaying: payload.p, now: now)
                effectivePlaying = resolved
                if !keep {
                    manualOverride = nil
                }
            } else {
                manualOverride = nil
            }
        }
        let ytID = BrowserMedia.youTubeVideoID(from: payload.u)
        let cachedOEmbed = ytID.flatMap { oEmbedCache[$0] }

        var resolvedTitle = payload.t.isEmpty ? chosen.locator.kind.shortName : payload.t
        var resolvedArtist = payload.a
        if let info = cachedOEmbed {
            if !info.title.isEmpty {
                resolvedTitle = info.title
            }
            if resolvedArtist.isEmpty || resolvedArtist == "YouTube" || resolvedArtist == "youtube.com" {
                resolvedArtist = info.author_name
            }
        }

        let isSame = isCurrentTab(chosen.locator)
            && track?.source == .browser(chosen.locator.kind)
            && (track?.title == resolvedTitle || track?.title == payload.t)

        if isSame, var existing = track {
            // Same tab, but it may have moved or changed address since the last scan.
            currentBrowserTab = chosen.locator
            currentBrowserHasJS = chosen.hasJSControl
            let positionChanged: Bool
            if chosen.hasJSControl {
                let predicted = existing.currentPosition(at: now)
                positionChanged = abs(predicted - payload.c) > 2.0
            } else {
                positionChanged = false
            }

            let changed = existing.isPlaying != effectivePlaying
                || existing.artist != resolvedArtist
                || existing.title != resolvedTitle
                || abs(existing.duration - payload.d) > 0.5
                || positionChanged
            if changed {
                existing.title = resolvedTitle
                existing.artist = resolvedArtist
                existing.album = payload.al
                existing.duration = payload.d
                existing.position = payload.c
                existing.isPlaying = effectivePlaying
                existing.positionTimestamp = now
                track = existing
            }
            return
        }

        currentBrowserTab = chosen.locator
        currentBrowserHasJS = chosen.hasJSControl
        track = NowPlayingTrack(
            title: resolvedTitle,
            artist: resolvedArtist,
            album: payload.al,
            duration: payload.d,
            position: payload.c,
            isPlaying: effectivePlaying,
            source: .browser(chosen.locator.kind),
            artwork: nil,
            accent: .white,
            positionTimestamp: now
        )

        let key = "browser:\(chosen.locator.kind.rawValue):\(ytID ?? payload.u):\(resolvedTitle)"
        lastArtworkKey = key
        if let artworkURL = BrowserMedia.artworkURL(for: payload) {
            fetchArtwork(from: artworkURL, expectedKey: key)
        }
        if let ytID, cachedOEmbed == nil {
            fetchYouTubeOEmbed(videoID: ytID, expectedKey: key)
        }
    }

    private func fetchYouTubeOEmbed(videoID: String, expectedKey: String) {
        guard let url = BrowserMedia.oEmbedURL(forVideoID: videoID) else { return }
        oEmbedTask?.cancel()
        oEmbedTask = Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled else { return }
                let info = try JSONDecoder().decode(YouTubeOEmbed.self, from: data)
                self.oEmbedCache[videoID] = info
                guard self.lastArtworkKey == expectedKey, var current = self.track else { return }
                if !info.title.isEmpty {
                    current.title = info.title
                }
                if current.artist.isEmpty || current.artist == "YouTube" || current.artist == "youtube.com" {
                    current.artist = info.author_name
                }
                self.track = current
            } catch {
                self.logger.debug("YouTube oEmbed load failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func fetchArtwork(from url: URL, expectedKey: String) {
        artworkTask?.cancel()
        artworkTask = Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled, let image = NSImage(data: data) else { return }
                self.applyArtwork(image, forKey: expectedKey)
            } catch {
                self.logger.debug("Artwork load failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func fetchSpotifyArtwork(expectedKey: String) {
        guard isAppRunning(for: .spotify) else { return }
        let script = "tell application \"Spotify\" to return artwork url of current track"
        guard let urlString = runAppleScript(script)?.stringValue,
              let url = URL(string: urlString) else {
            return
        }
        artworkTask?.cancel()
        artworkTask = Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled, let image = NSImage(data: data) else { return }
                self.applyArtwork(image, forKey: expectedKey)
            } catch {
                self.logger.debug("Spotify artwork load failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func applyArtwork(_ image: NSImage, forKey key: String) {
        guard lastArtworkKey == key, var current = track else { return }
        current.artwork = image
        current.accent = ArtworkColorExtractor.extractAccent(from: image)
        track = current
    }

    // MARK: - AppleScript helpers

    private func isAppRunning(for source: MediaSource) -> Bool {
        guard let bundleID = source.bundleIdentifier else { return false }
        return RunningApps.isRunning(bundleIdentifier: bundleID)
    }

    private func appleScriptAppName(for source: MediaSource) -> String? {
        switch source {
        case .music: "Music"
        case .spotify: "Spotify"
        case .browser, .app, .demo: nil
        }
    }

    @discardableResult
    private func runAppleScript(_ source: String) -> NSAppleEventDescriptor? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var errorDict: NSDictionary?
        let result = script.executeAndReturnError(&errorDict)
        if let errorDict {
            logger.debug("AppleScript error: \(errorDict.description, privacy: .public)")
            return nil
        }
        return result
    }

    // MARK: - Demo artwork

    private func makeDemoArtwork() -> NSImage {
        let size = NSSize(width: 256, height: 256)
        let image = NSImage(size: size)
        image.lockFocus()

        let bounds = NSRect(origin: .zero, size: size)
        NSColor(srgbRed: 0.08, green: 0.14, blue: 0.28, alpha: 1.0).setFill()
        bounds.fill()

        // Clean geometric horizon composition evocative of a night album cover.
        let sunRect = NSRect(x: 68, y: 112, width: 120, height: 120)
        NSColor(srgbRed: 0.96, green: 0.36, blue: 0.52, alpha: 1.0).setFill()
        NSBezierPath(ovalIn: sunRect).fill()

        let lowerRect = NSRect(x: 0, y: 0, width: 256, height: 112)
        NSColor(srgbRed: 0.05, green: 0.09, blue: 0.19, alpha: 1.0).setFill()
        lowerRect.fill()

        let horizonLine = NSRect(x: 0, y: 111, width: 256, height: 2)
        NSColor(srgbRed: 0.96, green: 0.58, blue: 0.68, alpha: 0.7).setFill()
        horizonLine.fill()

        image.unlockFocus()
        return image
    }
}
