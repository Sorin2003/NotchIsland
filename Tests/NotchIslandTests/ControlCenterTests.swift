import AppKit
import Foundation
import Testing
@testable import NotchIslandKit

/// Pretends to be macOS, and remembers what it was told.
private final class FakeSystem {
    var hasPlayer = true
    private(set) var commands: [MediaCommand] = []
    private(set) var positions: [Double] = []

    var player: SystemPlayer {
        SystemPlayer(
            exists: { self.hasPlayer },
            send: { self.commands.append($0); return true },
            seek: { self.positions.append($0) }
        )
    }
}

@Suite struct ControlCenterTests {
    private let system = FakeSystem()

    /// Never started, so it neither reads the real player nor asks real apps.
    private func service(askApps: @escaping () -> Void = {}) -> NowPlayingService {
        NowPlayingService(systemPlayer: system.player, askApps: { _ in askApps() })
    }

    private func song(_ title: String = "Song", app: String = "com.spotify.client", parentApp: String = "", isPlaying: Bool = true, artwork: Data? = nil) -> SystemTrack {
        SystemTrack(
            title: title, artist: "Artist", album: "Album", duration: 200, position: 50, rate: isPlaying ? 1 : 0,
            isPlaying: isPlaying, app: app, parentApp: parentApp, appName: "Some App", artwork: artwork
        )
    }

    private var picture: Data {
        let image = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { NSColor.systemPink.setFill(); $0.fill(); return true }
        return image.tiffRepresentation!
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<1500 where !condition() { try await Task.sleep(for: .milliseconds(2)) }
        try #require(condition())
    }

    // MARK: - What the script prints

    @Test func readsATrack() throws {
        let line = #"{"track":{"title":"A \"song\" 🎵","artist":"","album":"","duration":0,"position":1.5,"rate":2,"isPlaying":true,"app":"a","parentApp":"b","appName":"c","artwork":"aGk="}}"#
        guard case .track(let track) = try #require(SystemPlayerState(line: Data(line.utf8))) else {
            Issue.record("not a track")
            return
        }
        #expect(track.title == "A \"song\" 🎵")
        #expect(track.rate == 2)
        #expect(track.artwork == Data("hi".utf8))
    }

    @Test func readsTheOtherStates() {
        #expect(SystemPlayerState(line: Data("{}".utf8)) == .nothing)
        #expect(SystemPlayerState(line: Data(#"{"refused":true}"#.utf8)) == .refused)
        #expect(SystemPlayerState(line: Data("warning: something".utf8)) == nil)
    }

    @Test func readerPassesOnLongLines() async throws {
        let reader = NowPlayingReader(script: #"""
        ObjC.import("Foundation");
        function run() {
            const say = line => $.NSFileHandle.fileHandleWithStandardOutput.writeData($(line + "\n").dataUsingEncoding(4));
            say("{}");
            say(JSON.stringify({ track: { title: "x".repeat(300000), artist: "", album: "", duration: 0, position: 0, rate: 1, isPlaying: true, app: "a", parentApp: "", appName: "" } }));
        }
        """#)
        var states: [SystemPlayerState] = []
        reader.onChange = { states.append($0) }
        reader.start()
        try await wait { states.count >= 2 }
        reader.stop()
        #expect(states[0] == .nothing)
        guard case .track(let track) = states[1] else {
            Issue.record("not a track")
            return
        }
        #expect(track.title.count == 300_000)
    }

    @Test func readerThatKeepsFailingCountsAsRefused() async throws {
        let reader = NowPlayingReader(script: "throw new Error('no such class')")
        var states: [SystemPlayerState] = []
        reader.onChange = { states.append($0) }
        reader.start()
        try await wait { !states.isEmpty }
        reader.stop()
        #expect(states == [.refused])
    }

    // MARK: - What the island shows

    @Test func showsWhatControlCenterShows() {
        let service = service()
        service.update(to: .track(song(artwork: picture)))
        #expect(service.track?.title == "Song")
        #expect(service.track?.source == .spotify)
        #expect(service.track?.isPlaying == true)
        #expect(service.track?.artwork != nil)
    }

    @Test func artworkStaysUntilTheSongChanges() {
        let service = service()
        service.update(to: .track(song(artwork: picture)))
        service.update(to: .track(song(isPlaying: false)))
        #expect(service.track?.artwork != nil, "artwork is only sent when it changes")
        service.update(to: .track(song("Another song")))
        #expect(service.track?.artwork == nil)
    }

    @Test(arguments: [
        ("com.apple.Music", "", MediaSource.music),
        ("com.apple.WebKit.GPU", "com.apple.Safari", .browser(.safari)),
        ("com.google.Chrome", "", .browser(.chrome)),
        ("com.example.missing", "", .app(bundleIdentifier: "com.example.missing", name: "Some App")),
    ])
    func namesTheApp(app: String, parentApp: String, source: MediaSource) {
        #expect(NowPlayingService.source(of: song(app: app, parentApp: parentApp)) == source)
    }

    @Test func untitledMediaShowsItsApp() {
        let service = service()
        service.update(to: .track(song("", app: "com.google.Chrome")))
        #expect(service.track?.title == "Chrome")
    }

    @Test func positionFollowsTheSpeed() throws {
        let service = service()
        var fast = song()
        fast.rate = 2
        service.update(to: .track(fast))
        let track = try #require(service.track)
        #expect(track.currentPosition(at: track.positionTimestamp + 10) == 70)
    }

    @Test func aShortGapDoesNotEmptyTheIsland() async throws {
        let service = service()
        service.update(to: .track(song()))
        service.update(to: .nothing)
        #expect(service.track != nil)
        service.update(to: .track(song("Next video")))
        try await Task.sleep(for: .seconds(1.2))
        #expect(service.track?.title == "Next video")

        service.update(to: .nothing)
        try await wait { service.track == nil }
    }

    // MARK: - Controls

    @Test func buttonsGoToThePlayer() async throws {
        let service = service()
        service.update(to: .track(song()))
        service.togglePlayPause()
        try await wait { service.track?.isPlaying == false }
        service.nextTrack()
        try await wait { system.commands.count == 2 }
        service.previousTrack()
        try await wait { system.commands.count == 3 }
        service.seek(to: 120)
        #expect(system.commands == [.pause, .next, .previous])
        #expect(system.positions == [120])
        #expect(service.track?.position == 120)
    }

    @Test func anIgnoredCommandIsCorrected() async throws {
        let service = service()
        service.update(to: .track(song()))
        service.togglePlayPause()
        try await wait { service.track?.isPlaying == false }
        try await wait { service.track?.isPlaying == true }
    }

    @Test func playOpensThePickedAppWhenThePlayerIsGone() async throws {
        let service = service()
        var opened = 0
        service.openMusicApp = { opened += 1 }
        service.update(to: .track(song(isPlaying: false)))
        system.hasPlayer = false
        service.togglePlayPause()
        try await wait { opened == 1 }
        #expect(system.commands.isEmpty)
    }

    // MARK: - The backup

    @Test func asksTheAppsOnlyWhileMacOSRefuses() {
        var asked = 0
        let service = service(askApps: { asked += 1 })
        service.update(to: .nothing)
        service.update(to: .track(song()))
        #expect(asked == 0)

        service.update(to: .refused)
        service.update(to: .refused)
        #expect(asked == 1)
        #expect(service.asksApps)
        #expect(service.track == nil)

        service.update(to: .track(song()))
        #expect(!service.asksApps)
        #expect(service.track?.title == "Song")
    }

    @Test func findsThePlayingTab() {
        func candidate(_ tab: Int, _ title: String, playing: Bool = false) -> BrowserMediaCandidate {
            BrowserMediaCandidate(
                locator: BrowserTabLocator(kind: .safari, windowID: "1", tab: tab, tabID: nil, url: "https://example.com/\(tab)"),
                payload: BrowserMediaPayload(t: title, a: "", al: "", p: playing, c: 0, d: 0, art: "", u: ""),
                isActiveTab: false, hasJSControl: false
            )
        }
        let tabs = [candidate(1, "News", playing: true), candidate(2, "(3) Building a desk - YouTube"), candidate(3, "")]
        #expect(BrowserMedia.tab(playing: "Building a desk", among: tabs)?.tab == 2)
        #expect(BrowserMedia.tab(playing: "Something else", among: tabs)?.tab == 1)
        #expect(BrowserMedia.tab(playing: "", among: [tabs[2]]) == nil)
    }
}
