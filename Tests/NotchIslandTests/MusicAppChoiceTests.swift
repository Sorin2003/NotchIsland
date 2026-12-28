import Foundation
import Testing
@testable import NotchIslandKit

/// Keeps settings in memory, so the tests leave no preference files behind.
private nonisolated final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]

    override func string(forKey key: String) -> String? { values[key] as? String }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
}

/// The apps on a pretend Mac.
private final class FakeMac {
    var apps = ["com.apple.Music": "Music", "com.spotify.client": "Spotify", "com.example.radio": "Radio"]

    func find(_ identifier: String) -> MusicApp? {
        apps[identifier].map { MusicApp(bundleIdentifier: identifier, name: $0) }
    }
}

@Suite struct MusicAppChoiceTests {
    private let mac = FakeMac()
    private let defaults = MemoryDefaults()

    private func choice() -> MusicAppChoice {
        MusicAppChoice(defaults: defaults, find: mac.find)
    }

    @Test func opensAppleMusicUntilChanged() {
        #expect(choice().options.map(\.name) == ["Music", "Spotify"])
        #expect(choice().current?.name == "Music")
    }

    @Test func remembersTheChoice() {
        choice().pick("com.spotify.client")
        #expect(choice().current?.name == "Spotify")
    }

    @Test func anyOtherAppCanBePicked() {
        choice().pick("com.example.radio")
        #expect(choice().options.map(\.name) == ["Music", "Spotify", "Radio"])
        #expect(choice().current?.name == "Radio")
    }

    @Test func onlyInstalledAppsAreOffered() {
        mac.apps["com.spotify.client"] = nil
        #expect(choice().options.map(\.name) == ["Music"])
    }

    @Test func choiceReturnsWithItsApp() {
        let choice = choice()
        choice.pick("com.example.radio")

        mac.apps["com.example.radio"] = nil
        choice.refresh()
        #expect(choice.options.map(\.name) == ["Music", "Spotify"])
        #expect(choice.current?.name == "Music")

        mac.apps["com.example.radio"] = "Radio"
        choice.refresh()
        #expect(choice.current?.name == "Radio")
    }
}
