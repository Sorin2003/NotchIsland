import Foundation
import Testing
@testable import NotchIslandKit

/// Pretends to be macOS, and remembers what it was told.
private final class FakeSystem {
    var hasPlayer = false
    private(set) var questions = 0
    private(set) var commands: [MediaCommand] = []
    var opened = 0

    var player: SystemPlayer {
        SystemPlayer(
            exists: { self.questions += 1; return self.hasPlayer },
            send: { self.commands.append($0); return true },
            seek: { _ in }
        )
    }
}

@Suite struct PlayWithoutPlayerTests {
    private let system = FakeSystem()

    /// A YouTube tab in a browser that does not allow JavaScript. The service is never started, so nothing real is read.
    private func service(isPlaying: Bool) -> NowPlayingService {
        let service = NowPlayingService(systemPlayer: system.player)
        service.openMusicApp = { self.system.opened += 1 }
        service.currentBrowserTab = BrowserTabLocator(kind: .safari, windowID: "1", tab: 1, tabID: nil, url: "https://example.com")
        service.track = NowPlayingTrack(
            title: "Video", artist: "", album: "", duration: 0, position: 0, isPlaying: isPlaying,
            source: .browser(.safari), artwork: nil, accent: .white, positionTimestamp: Date()
        )
        return service
    }

    private func settle(_ expectedQuestions: Int = 1) async throws {
        for _ in 0..<500 where system.questions < expectedQuestions { try await Task.sleep(for: .milliseconds(2)) }
        try await Task.sleep(for: .milliseconds(10))
        try #require(system.questions == expectedQuestions)
    }

    @Test func playOpensThePickedAppWhenNothingCanPlay() async throws {
        let service = service(isPlaying: false)
        service.togglePlayPause()
        try await settle()
        #expect(system.opened == 1)
        #expect(system.commands.isEmpty, "macOS would open Apple Music")
        #expect(service.track?.isPlaying == false)
    }

    @Test func playGoesToThePlayerThatExists() async throws {
        system.hasPlayer = true
        let service = service(isPlaying: false)
        service.togglePlayPause()
        try await settle()
        #expect(system.commands == [.play])
        #expect(system.opened == 0)
        #expect(service.track?.isPlaying == true)
    }

    @Test func pauseNeverOpensAnApp() async throws {
        let service = service(isPlaying: true)
        service.togglePlayPause()
        try await settle()
        #expect(system.commands == [.pause])
        #expect(system.opened == 0)
    }

    @Test func skippingNeedsAPlayer() async throws {
        let service = service(isPlaying: false)
        service.nextTrack()
        service.previousTrack()
        try await settle(2)
        #expect(system.commands.isEmpty)
        #expect(system.opened == 0)
    }
}
