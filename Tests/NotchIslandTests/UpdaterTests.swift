import Foundation
import Testing
@testable import NotchIslandKit

/// Answers like GitHub, and can hold its answers back.
private final class FakeGitHub {
    var newest: String?
    var isHolding = false
    private(set) var asked = 0
    private(set) var answered = 0

    init(newest: String?) {
        self.newest = newest
    }

    func answer() async throws -> Data {
        asked += 1
        defer { answered += 1 }
        while isHolding { try await Task.sleep(for: .milliseconds(2)) }
        guard let newest else { throw URLError(.notConnectedToInternet) }
        return Data(#"{"tag_name": "v\#(newest)", "assets": [{"name": "NotchIsland.dmg", "browser_download_url": "https://example.com/NotchIsland.dmg"}]}"#.utf8)
    }
}

@Suite struct UpdaterTests {
    private func updater(_ gitHub: FakeGitHub) -> Updater {
        Updater(installedVersion: "1.1.0", fetchNewest: { try await gitHub.answer() })
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<1000 where !condition() { try await Task.sleep(for: .milliseconds(2)) }
        // Lets the updater take in the answer.
        try await Task.sleep(for: .milliseconds(10))
        try #require(condition())
    }

    private func offeredVersion(_ updater: Updater) -> String? {
        guard case .available(let release) = updater.status else { return nil }
        return release.version
    }

    @Test func everyOpeningOfTheSettingsLooksForUpdates() async throws {
        let gitHub = FakeGitHub(newest: "1.1.0")
        let updater = updater(gitHub)
        let geometry = NotchGeometry(
            frameWidth: 1512, safeTop: 32, leftAuxWidth: 663, rightAuxWidth: 663, menuBarHeight: 33
        )
        let media = NowPlayingService()
        media.setDemo(true)
        let state = NotchViewModel(mediaService: media, updater: updater, geometry: geometry)

        state.setShowingSettings(true)
        try await wait { gitHub.answered == 1 }
        #expect(updater.status == .upToDate)
        state.setShowingSettings(false)

        gitHub.newest = "1.1.1"
        state.setShowingSettings(true)
        try await wait { gitHub.answered == 2 }
        #expect(offeredVersion(updater) == "1.1.1")
    }

    @Test func oneQuestionAtATime() async throws {
        let gitHub = FakeGitHub(newest: "1.1.1")
        gitHub.isHolding = true
        let updater = updater(gitHub)
        updater.checkNow()
        while gitHub.asked == 0 { await Task.yield() }
        updater.checkNow()
        gitHub.isHolding = false
        try await wait { gitHub.answered == 1 }
        #expect(gitHub.asked == 1)
        #expect(offeredVersion(updater) == "1.1.1")
    }

    @Test func offerStaysWithoutAnAnswer() async throws {
        let gitHub = FakeGitHub(newest: "1.1.1")
        let updater = updater(gitHub)
        updater.checkNow()
        try await wait { gitHub.answered == 1 }
        gitHub.newest = nil
        updater.checkNow()
        try await wait { gitHub.answered == 2 }
        #expect(offeredVersion(updater) == "1.1.1")
    }

    @Test func lateAnswerDoesNotUndoAnInstallation() async throws {
        let gitHub = FakeGitHub(newest: "1.1.1")
        let updater = updater(gitHub)
        updater.checkNow()
        try await wait { gitHub.answered == 1 }

        gitHub.isHolding = true
        updater.checkNow()
        try await wait { gitHub.asked == 2 }
        // The test runner is not an app, so this fails before it downloads anything.
        updater.install()
        try await wait { if case .failed = updater.status { true } else { false } }
        gitHub.isHolding = false
        try await wait { gitHub.answered == 2 }
        guard case .failed = updater.status else {
            Issue.record("The answer replaced the result of the installation: \(updater.status)")
            return
        }
    }
}
