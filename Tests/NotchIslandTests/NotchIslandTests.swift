import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import NotchIslandKit

@MainActor
struct NotchIslandTests {
    @Test func notchedMacBookGeometry() {
        let geometry = NotchGeometry(
            frameWidth: 1512,
            safeTop: 38,
            leftAuxWidth: 662,
            rightAuxWidth: 662,
            menuBarHeight: 38,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982)
        )

        #expect(geometry.hasHardwareNotch == true)
        #expect(geometry.notchWidth == 188)
        #expect(geometry.notchHeight == 38)
        #expect(geometry.idleSize == CGSize(width: 188, height: 38))
        #expect(geometry.compactSize == CGSize(width: 188 + (NotchGeometry.compactEarWidth + NotchGeometry.compactShoulderInset) * 2, height: 38))
        #expect(geometry.expandedSize.width >= 400)
        #expect(geometry.expandedSize.height == 38 + NotchGeometry.expandedBodyHeight)
    }

    @Test func externalDisplayFallbackGeometry() {
        let geometry = NotchGeometry(
            frameWidth: 2560,
            safeTop: 0,
            leftAuxWidth: nil,
            rightAuxWidth: nil,
            menuBarHeight: 24,
            screenFrame: CGRect(x: 0, y: 0, width: 2560, height: 1440)
        )

        #expect(geometry.hasHardwareNotch == false)
        #expect(geometry.notchWidth == NotchGeometry.fallbackNotchWidth)
        #expect(geometry.notchHeight == 24)
        #expect(geometry.idleSize == .zero)
    }

    @Test func externalDisplayZeroMenuBarFallsBackToDefaultHeight() {
        let geometry = NotchGeometry(
            frameWidth: 1920,
            safeTop: 0,
            leftAuxWidth: nil,
            rightAuxWidth: nil,
            menuBarHeight: 0
        )

        #expect(geometry.notchHeight == NotchGeometry.fallbackMenuBarHeight)
    }

    @Test func islandScreenRectIsTopCentered() {
        let geometry = NotchGeometry(
            frameWidth: 1512,
            safeTop: 38,
            leftAuxWidth: 662,
            rightAuxWidth: 662,
            menuBarHeight: 38,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982)
        )
        let rect = geometry.islandScreenRect(for: CGSize(width: 400, height: 170))
        #expect(rect.midX == 756)
        #expect(rect.maxY == 982)
        #expect(rect.minY == 812)
        #expect(rect.width == 400)
    }

    struct PresentationCase: Sendable {
        let hasMedia: Bool
        let isHovering: Bool
        let isPinned: Bool
        let expected: NotchPresentation
    }

    @Test(arguments: [
        PresentationCase(hasMedia: false, isHovering: false, isPinned: false, expected: .idle),
        PresentationCase(hasMedia: true,  isHovering: false, isPinned: false, expected: .compact),
        PresentationCase(hasMedia: false, isHovering: true,  isPinned: false, expected: .expanded(pinned: false)),
        PresentationCase(hasMedia: true,  isHovering: true,  isPinned: false, expected: .expanded(pinned: false)),
        PresentationCase(hasMedia: false, isHovering: false, isPinned: true,  expected: .expanded(pinned: true)),
        PresentationCase(hasMedia: true,  isHovering: false, isPinned: true,  expected: .expanded(pinned: true)),
        PresentationCase(hasMedia: false, isHovering: true,  isPinned: true,  expected: .expanded(pinned: true)),
        PresentationCase(hasMedia: true,  isHovering: true,  isPinned: true,  expected: .expanded(pinned: true))
    ])
    func presentationResolution(item: PresentationCase) {
        let actual = NotchPresentation.resolve(
            hasMedia: item.hasMedia,
            isHovering: item.isHovering,
            isPinned: item.isPinned
        )
        #expect(actual == item.expected)
    }

    @Test(arguments: [
        (0.0, "0:00"),
        (65.0, "1:05"),
        (3725.0, "1:02:05"),
        (-3.0, "0:00"),
        (Double.nan, "0:00"),
        (Double.infinity, "0:00"),
        (243.9, "4:03")
    ])
    func timeFormatting(seconds: Double, expected: String) {
        #expect(TimeFormatting.string(seconds: seconds) == expected)
    }

    @Test func remainingTimeFormatting() {
        #expect(TimeFormatting.remainingString(elapsed: 86, duration: 243) == "-2:37")
        #expect(TimeFormatting.remainingString(elapsed: 300, duration: 243) == "-0:00")
    }

    @Test func browserParseValidAndGarbageLines() {
        let stdout = [
            "META\t0",
            "JS\t900\t71\t2\t1\thttps://www.youtube.com/watch?v=abc123\t{\"t\":\"(12) Intro - YouTube\",\"a\":\"youtube.com\",\"al\":\"\",\"p\":true,\"c\":12.5,\"d\":120,\"art\":\"\",\"u\":\"https://www.youtube.com/watch?v=abc123\"}",
            "garbage line without separator",
            "JS\t901\t72\tbad\t0\thttps://example.com\t{\"t\":\"Broken\",\"a\":\"\",\"al\":\"\",\"p\":false,\"c\":0,\"d\":0,\"art\":\"\",\"u\":\"\"}",
            "JS\t901\t73\t1\t0\thttps://example.com/\t{\"t\":\"Podcast\",\"a\":\"Host\",\"al\":\"Show\",\"p\":false,\"c\":45,\"d\":600,\"art\":\"https://example.com/art.jpg\",\"u\":\"https://example.com\"}"
        ].joined(separator: "\n")

        let result = BrowserMedia.parse(kind: .chrome, stdout: stdout, stderr: "", status: 0)
        guard case .scanned(let items, let jsDisabled) = result else {
            Issue.record("Expected scanned result, got \(result)")
            return
        }

        #expect(jsDisabled == false)
        #expect(items.count == 2)
        #expect(items[0].locator == BrowserTabLocator(kind: .chrome, windowID: "900", tab: 2, tabID: "71", url: "https://www.youtube.com/watch?v=abc123"))
        #expect(items[0].payload.t == "Intro")
        #expect(items[0].payload.p == true)
        #expect(items[0].payload.c == 12.5)
        #expect(items[0].payload.d == 120)
        #expect(items[0].isActiveTab == true)
        #expect(items[0].hasJSControl == true)

        #expect(items[1].locator == BrowserTabLocator(kind: .chrome, windowID: "901", tab: 1, tabID: "73", url: "https://example.com/"))
        #expect(items[1].payload.t == "Podcast")
        #expect(items[1].payload.p == false)
        #expect(items[1].payload.art == "https://example.com/art.jpg")
        #expect(items[1].isActiveTab == false)
        #expect(items[1].hasJSControl == true)
    }

    @Test func browserParseTabFallbackWithJSDisabled() {
        let stdout = [
            "META\t1",
            "TAB\t900\t\t1\t0\thttps://mail.google.com/mail/u/0/#inbox\tMesaje primite (3.223) - Gmail",
            "TAB\t900\t\t2\t0\thttps://app.alignerr.com/home\tAlignerr | Powered by Labelbox",
            "TAB\t900\t\t5\t1\thttps://www.youtube.com/watch?v=QHbO_7Rit4Q\t(320) Why France Has Given Up on Europe - YouTube"
        ].joined(separator: "\n")

        let playingResult = BrowserMedia.parse(
            kind: .safari,
            stdout: stdout,
            stderr: "",
            status: 0,
            browserIsPlayingAudio: true
        )
        guard case .scanned(let playingItems, let jsDisabledPlaying) = playingResult else {
            Issue.record("Expected scanned result, got \(playingResult)")
            return
        }
        #expect(jsDisabledPlaying == true)
        #expect(playingItems.count == 1)
        #expect(playingItems[0].locator == BrowserTabLocator(kind: .safari, windowID: "900", tab: 5, tabID: nil, url: "https://www.youtube.com/watch?v=QHbO_7Rit4Q"))
        #expect(playingItems[0].payload.t == "Why France Has Given Up on Europe")
        #expect(playingItems[0].payload.a == "YouTube")
        #expect(playingItems[0].payload.p == true)
        #expect(playingItems[0].hasJSControl == false)
        #expect(playingItems[0].isActiveTab == true)

        let pausedResult = BrowserMedia.parse(
            kind: .safari,
            stdout: stdout,
            stderr: "",
            status: 0,
            browserIsPlayingAudio: false
        )
        guard case .scanned(let pausedItems, let jsDisabledPaused) = pausedResult else {
            Issue.record("Expected scanned result, got \(pausedResult)")
            return
        }
        #expect(jsDisabledPaused == true)
        #expect(pausedItems.count == 1)
        #expect(pausedItems[0].payload.p == false)
    }

    @Test func browserParseNotPermitted() {
        let stderr = "0:45: execution error: Google Chrome got an error: Not authorized to send Apple events to Google Chrome. (-1743)"
        let result = BrowserMedia.parse(kind: .chrome, stdout: "", stderr: stderr, status: 1)
        #expect(result == .notPermitted)
    }

    @Test func browserYouTubeVideoIDExtraction() {
        #expect(BrowserMedia.youTubeVideoID(from: "https://www.youtube.com/watch?v=QHbO_7Rit4Q") == "QHbO_7Rit4Q")
        #expect(BrowserMedia.youTubeVideoID(from: "https://music.youtube.com/watch?v=abc123&list=RD") == "abc123")
        #expect(BrowserMedia.youTubeVideoID(from: "https://www.youtube.com/shorts/shortID9") == "shortID9")
        #expect(BrowserMedia.youTubeVideoID(from: "https://www.youtube.com/live/liveID42") == "liveID42")
        #expect(BrowserMedia.youTubeVideoID(from: "https://youtu.be/xyz789") == "xyz789")
        #expect(BrowserMedia.youTubeVideoID(from: "https://www.youtube.com/") == nil)
        #expect(BrowserMedia.youTubeVideoID(from: "https://mail.google.com/mail/u/0/#inbox") == nil)
    }

    @Test func browserCleanTabTitle() {
        #expect(BrowserMedia.cleanTabTitle("(320) Why France Has Given Up on Europe - YouTube") == "Why France Has Given Up on Europe")
        #expect(BrowserMedia.cleanTabTitle("Midnight City - YouTube Music") == "Midnight City")
        #expect(BrowserMedia.cleanTabTitle("Alignerr | Powered by Labelbox") == "Alignerr | Powered by Labelbox")
        #expect(BrowserMedia.cleanTabTitle("Stream Name - Twitch") == "Stream Name")
        #expect(BrowserMedia.cleanTabTitle("Short Film on Vimeo") == "Short Film")
    }

    @Test func powerAssertionMediaMatching() {
        #expect(
            PowerAssertionDetector.matchesMediaAssertion(
                kindBundleID: "com.apple.Safari",
                browserPIDs: [1213],
                ownerPID: 1213,
                assertionType: "PreventUserIdleDisplaySleep",
                assertionName: "com.apple.WebCore: HTMLMediaElement playback"
            ) == true
        )
        #expect(
            PowerAssertionDetector.matchesMediaAssertion(
                kindBundleID: "com.apple.Safari",
                browserPIDs: [1213],
                ownerPID: 614,
                assertionType: "PreventUserIdleSystemSleep",
                assertionName: "app<application.com.apple.Safari.589176.589754(501)>614-1213-214974:WebKit Media Playback"
            ) == true
        )
        #expect(
            PowerAssertionDetector.matchesMediaAssertion(
                kindBundleID: "com.google.Chrome",
                browserPIDs: [4200],
                ownerPID: 4200,
                assertionType: "NoDisplaySleepAssertion",
                assertionName: "Video Wake Lock"
            ) == true
        )
        #expect(
            PowerAssertionDetector.matchesMediaAssertion(
                kindBundleID: "com.apple.Safari",
                browserPIDs: [1213],
                ownerPID: 951,
                assertionType: "PreventUserIdleSystemSleep",
                assertionName: "Handoff"
            ) == false
        )
    }

    @Test func browserArtworkURLResolution() {
        let httpArt = BrowserMediaPayload(
            t: "A", a: "B", al: "", p: true, c: 0, d: 10,
            art: "https://cdn.example.com/cover.png",
            u: "https://www.youtube.com/watch?v=abc123&t=5"
        )
        #expect(BrowserMedia.artworkURL(for: httpArt) == URL(string: "https://cdn.example.com/cover.png"))

        let ytWatch = BrowserMediaPayload(
            t: "A", a: "B", al: "", p: true, c: 0, d: 10,
            art: "",
            u: "https://www.youtube.com/watch?v=abc123&t=5"
        )
        #expect(BrowserMedia.artworkURL(for: ytWatch) == URL(string: "https://i.ytimg.com/vi/abc123/hqdefault.jpg"))

        let ytShorts = BrowserMediaPayload(
            t: "A", a: "B", al: "", p: true, c: 0, d: 10,
            art: "",
            u: "https://www.youtube.com/shorts/short99"
        )
        #expect(BrowserMedia.artworkURL(for: ytShorts) == URL(string: "https://i.ytimg.com/vi/short99/hqdefault.jpg"))

        let ytLive = BrowserMediaPayload(
            t: "A", a: "B", al: "", p: true, c: 0, d: 10,
            art: "",
            u: "https://www.youtube.com/live/live99"
        )
        #expect(BrowserMedia.artworkURL(for: ytLive) == URL(string: "https://i.ytimg.com/vi/live99/hqdefault.jpg"))

        let ytShort = BrowserMediaPayload(
            t: "A", a: "B", al: "", p: true, c: 0, d: 10,
            art: "",
            u: "https://youtu.be/xyz"
        )
        #expect(BrowserMedia.artworkURL(for: ytShort) == URL(string: "https://i.ytimg.com/vi/xyz/hqdefault.jpg"))

        let otherSite = BrowserMediaPayload(
            t: "A", a: "B", al: "", p: true, c: 0, d: 10,
            art: "",
            u: "https://vimeo.com/12345"
        )
        #expect(BrowserMedia.artworkURL(for: otherSite) == nil)
    }

    @Test func browserEmbeddedJavaScriptHasNoQuotesOrBackslashes() {
        let scripts = [
            BrowserMedia.scanJavaScript,
            BrowserMedia.controlJavaScript(for: .togglePlayPause),
            BrowserMedia.controlJavaScript(for: .seek(seconds: 42.5)),
            BrowserMedia.controlJavaScript(for: .previous),
            BrowserMedia.controlJavaScript(for: .next)
        ]

        for js in scripts {
            #expect(!js.contains("\""))
            #expect(!js.contains("\\"))
        }
    }

    @Test func manualPlaybackOverrideHysteresis() {
        let base = Date(timeIntervalSince1970: 1_000)
        let locator = safariTab(window: "900", tab: 4, url: "https://www.youtube.com/watch?v=abc")
        let override = ManualPlaybackOverride(
            locator: locator,
            expectedPlaying: false,
            expiresAt: base.addingTimeInterval(6.0)
        )

        // While assertion still lags as playing before expiry, hold expected paused state.
        let held = override.resolve(reportedPlaying: true, now: base.addingTimeInterval(2.5))
        #expect(held.effectivePlaying == false)
        #expect(held.keepOverride == true)

        // As soon as reported state matches expected state, drop the override immediately.
        let caughtUp = override.resolve(reportedPlaying: false, now: base.addingTimeInterval(3.0))
        #expect(caughtUp.effectivePlaying == false)
        #expect(caughtUp.keepOverride == false)

        // After expiry, trust reported state again and drop override.
        let expired = override.resolve(reportedPlaying: true, now: base.addingTimeInterval(6.0))
        #expect(expired.effectivePlaying == true)
        #expect(expired.keepOverride == false)
    }

    @Test func laptopScreenSelectionIgnoresExternalMonitors() {
        // Case 1: External primary monitor + built-in notched laptop display.
        let mixed = [
            NotchGeometry.ScreenCandidate(index: 0, isBuiltIn: false, safeAreaTop: 0),
            NotchGeometry.ScreenCandidate(index: 1, isBuiltIn: true, safeAreaTop: 32)
        ]
        #expect(NotchGeometry.selectLaptopScreenIndex(from: mixed) == 1)

        // Case 2: Built-in laptop display reporting safeAreaTop == 0 alongside two external displays.
        let scaledBuiltIn = [
            NotchGeometry.ScreenCandidate(index: 0, isBuiltIn: false, safeAreaTop: 0),
            NotchGeometry.ScreenCandidate(index: 1, isBuiltIn: true, safeAreaTop: 0),
            NotchGeometry.ScreenCandidate(index: 2, isBuiltIn: false, safeAreaTop: 0)
        ]
        #expect(NotchGeometry.selectLaptopScreenIndex(from: scaledBuiltIn) == 1)

        // Case 3: Clamshell mode with only external monitors returns nil.
        let externalOnly = [
            NotchGeometry.ScreenCandidate(index: 0, isBuiltIn: false, safeAreaTop: 0),
            NotchGeometry.ScreenCandidate(index: 1, isBuiltIn: false, safeAreaTop: 0)
        ]
        #expect(NotchGeometry.selectLaptopScreenIndex(from: externalOnly) == nil)
    }

    @Test func panelAndHitRectTrackSecondaryScreenCoordinates() {
        // Laptop screen positioned to the left of an external primary display.
        let geometry = NotchGeometry(
            frameWidth: 1512,
            safeTop: 38,
            leftAuxWidth: 662,
            rightAuxWidth: 662,
            menuBarHeight: 38,
            screenFrame: CGRect(x: -1512, y: 120, width: 1512, height: 982)
        )
        let rect = geometry.islandScreenRect(for: CGSize(width: 400, height: 174))
        #expect(rect.midX == -756)
        #expect(rect.maxY == 1102)
        #expect(rect.width == 400)
    }

    // MARK: - Finding the right tab

    private func safariTab(window: String, tab: Int, url: String) -> BrowserTabLocator {
        BrowserTabLocator(kind: .safari, windowID: window, tab: tab, tabID: nil, url: url)
    }

    private struct FakeWindow {
        let id: String
        var urls: [String] = []
        var tabIDs: [String] = []
    }

    /// Runs the real lookup script against made-up windows, listed front to back.
    /// Returns "window:tab", or "0:0" when the tab is gone.
    private func locate(_ locator: BrowserTabLocator, in windows: [FakeWindow]) async -> String {
        func list(_ values: [String]) -> String {
            "{" + values.map(BrowserMedia.appleScriptLiteral).joined(separator: ", ") + "}"
        }
        let body = BrowserMedia.locateTabLines(for: locator).map {
            $0.replacingOccurrences(of: "count of windows", with: "count of fakeIDs")
                .replacingOccurrences(of: "URL of tabs of window w", with: "item w of fakeURLs")
                .replacingOccurrences(of: "id of tabs of window w", with: "item w of fakeTabIDs")
                .replacingOccurrences(of: "id of window w", with: "item w of fakeIDs")
        }
        let script = [
            "set fakeIDs to \(list(windows.map(\.id)))",
            "set fakeURLs to {\(windows.map { list($0.urls) }.joined(separator: ", "))}",
            "set fakeTabIDs to {\(windows.map { list($0.tabIDs) }.joined(separator: ", "))}"
        ] + body + ["return (foundW as text) & \":\" & (foundT as text)"]
        let output = await ScriptRunner.run(script.joined(separator: "\n"))
        #expect(output.stderr == "")
        return output.stdout
    }

    @Test func safariTabIsFoundAfterWindowsAreReordered() async {
        let video = "https://www.youtube.com/watch?v=abc"
        let playing = safariTab(window: "10", tab: 2, url: video)
        let mail = FakeWindow(id: "20", urls: ["https://mail.example.com/", "https://www.youtube.com/watch?v=other"])
        let home = FakeWindow(id: "10", urls: ["https://example.com/", video])

        #expect(await locate(playing, in: [home, mail]) == "1:2")
        #expect(await locate(playing, in: [mail, home]) == "2:2")
    }

    @Test func safariTabIsFoundAfterItMoves() async {
        let video = "https://www.youtube.com/watch?v=abc"
        let playing = safariTab(window: "10", tab: 2, url: video)

        // A tab to its left was closed, and another YouTube tab now sits in its old place.
        let shifted = FakeWindow(id: "10", urls: [video, "https://www.youtube.com/watch?v=other"])
        #expect(await locate(playing, in: [shifted]) == "1:1")

        // The same address is open twice: keep the one in the remembered place.
        let duplicate = FakeWindow(id: "20", urls: [video])
        let home = FakeWindow(id: "10", urls: ["https://example.com/", video])
        #expect(await locate(playing, in: [duplicate, home]) == "2:2")
    }

    @Test func safariTabThatChangedAddressIsMatchedOnlyOnTheSameSite() async {
        let playing = safariTab(window: "10", tab: 1, url: "https://www.youtube.com/watch?v=abc")

        let autoplayed = FakeWindow(id: "10", urls: ["https://www.youtube.com/watch?v=next"])
        #expect(await locate(playing, in: [autoplayed]) == "1:1")

        // Video ids are case-sensitive, so this is a different video elsewhere, not a match.
        let otherCase = FakeWindow(id: "20", urls: ["https://www.youtube.com/watch?v=ABC"])
        #expect(await locate(playing, in: [otherCase]) == "0:0")

        let leftSite = FakeWindow(id: "10", urls: ["https://bank.example.com/"])
        #expect(await locate(playing, in: [leftSite]) == "0:0")
    }

    @Test func chromiumTabIsFoundByItsID() async {
        let playing = BrowserTabLocator(kind: .chrome, windowID: "10", tab: 1, tabID: "1718237654", url: "https://a.example/")
        let windows = [
            FakeWindow(id: "20", tabIDs: ["1718237653"]),
            FakeWindow(id: "30", tabIDs: ["5", "1718237654"])
        ]
        #expect(await locate(playing, in: windows) == "2:2")
        #expect(await locate(playing, in: [windows[0]]) == "0:0")
    }

    @Test func sameTabIgnoresPositionWhenThereIsAnID() {
        func chrome(_ window: String, _ tab: Int, _ id: String) -> BrowserTabLocator {
            BrowserTabLocator(kind: .chrome, windowID: window, tab: tab, tabID: id, url: "https://a.example/")
        }
        #expect(chrome("1", 1, "7").isSameTab(as: chrome("2", 4, "7")))
        #expect(!chrome("1", 1, "7").isSameTab(as: chrome("1", 1, "8")))

        let safari = safariTab(window: "1", tab: 1, url: "https://a.example/")
        #expect(safari.isSameTab(as: safariTab(window: "1", tab: 1, url: "https://b.example/")))
        #expect(!safari.isSameTab(as: safariTab(window: "2", tab: 1, url: "https://a.example/")))
    }

    @Test func appleScriptLiteralCannotBeEscapedByAPage() async {
        let hostile = "https://a.example/?q=\"\\\" & (do shell script \"echo hacked\") & \""
        let output = await ScriptRunner.run("return \(BrowserMedia.appleScriptLiteral(hostile))")
        #expect(output.stdout == hostile)
    }

    @Test func runningAppsAreFoundByIdentifier() {
        #expect(RunningApps.isRunning(bundleIdentifier: "com.apple.finder"))
        #expect(!RunningApps.isRunning(bundleIdentifier: "com.example.not-installed"))
    }

    // MARK: - Generated scripts

    /// Compiles without running, so no browser is contacted. A browser that is not installed is
    /// skipped, because macOS would ask where it is.
    @Test(arguments: BrowserKind.allCases)
    func scriptsCompileForInstalledBrowser(kind: BrowserKind) throws {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: kind.bundleIdentifier) != nil else { return }

        let tab = BrowserTabLocator(kind: kind, windowID: "10", tab: 2, tabID: kind.isSafari ? nil : "77", url: "https://a.example/?q=\"")
        var scripts = ["scan": BrowserMedia.scanScript(for: kind), "focus": BrowserMedia.focusScript(for: tab)]
        if kind.supportsJavaScript {
            scripts["seek"] = BrowserMedia.tabScript(for: tab, action: .seek(seconds: 3))
        }
        for (name, source) in scripts {
            var error: NSDictionary?
            let compiled = try #require(NSAppleScript(source: source)).compileAndReturnError(&error)
            #expect(compiled, "\(kind.appName) \(name): \(error?[NSAppleScript.errorMessage] ?? "unknown error")")
        }
    }

    @Test func operaIsScannedByTitleWithoutJavaScript() async {
        // The real scan script, with one made-up window in place of Opera's.
        let script = BrowserMedia.scanScript(for: .opera)
            .replacingOccurrences(of: "tell application \"Opera\"\n", with: """
            set fakeURLs to {"https://mail.example.com/", "https://www.youtube.com/watch?v=abc"}
            set fakeTitles to {"Inbox", "(3) Midnight City - YouTube"}

            """)
            .replacingOccurrences(of: "\nend tell", with: "")
            .replacingOccurrences(of: "count of windows", with: "1")
            .replacingOccurrences(of: "count of tabs of window w", with: "count of fakeURLs")
            .replacingOccurrences(of: "active tab index of window w", with: "2")
            .replacingOccurrences(of: "id of window w", with: "900")
            .replacingOccurrences(of: "set theTab to tab t of window w", with: "")
            .replacingOccurrences(of: "id of theTab", with: "(70 + t)")
            .replacingOccurrences(of: "URL of theTab", with: "item t of fakeURLs")
            .replacingOccurrences(of: "title of theTab", with: "item t of fakeTitles")
        let output = await ScriptRunner.run(script)
        #expect(output.stderr == "")

        let result = BrowserMedia.parse(
            kind: .opera, stdout: output.stdout, stderr: output.stderr, status: output.status, browserIsPlayingAudio: true
        )
        guard case .scanned(let items, let jsDisabled) = result else {
            Issue.record("Expected scanned result, got \(result)")
            return
        }
        // Opera has no setting to turn on, so it must not ask for one.
        #expect(jsDisabled == false)
        #expect(BrowserKind.opera.setupHint == nil)
        #expect(items.count == 1)
        #expect(items.first?.payload.t == "Midnight City")
        #expect(items.first?.payload.p == true)
        #expect(items.first?.hasJSControl == false)
        #expect(items.first?.locator == BrowserTabLocator(
            kind: .opera, windowID: "900", tab: 2, tabID: "72", url: "https://www.youtube.com/watch?v=abc"
        ))
    }

    // MARK: - Choosing a player

    private func track(_ source: MediaSource, playing: Bool) -> NowPlayingTrack {
        NowPlayingTrack(
            title: "T", artist: "A", album: "", duration: 100, position: 0, isPlaying: playing,
            source: source, artwork: nil, accent: .white, positionTimestamp: Date(timeIntervalSince1970: 0)
        )
    }

    @Test func playingPlayerWinsOverPausedOne() {
        let pausedMusic = track(.music, playing: false)
        let playingMusic = track(.music, playing: true)
        let pausedSpotify = track(.spotify, playing: false)
        let playingSpotify = track(.spotify, playing: true)

        #expect(NowPlayingService.preferredTrack(polling: [{ pausedMusic }, { playingSpotify }])?.source == .spotify)
        #expect(NowPlayingService.preferredTrack(polling: [{ playingMusic }, { playingSpotify }])?.source == .music)
        #expect(NowPlayingService.preferredTrack(polling: [{ pausedMusic }, { pausedSpotify }])?.source == .music)
        #expect(NowPlayingService.preferredTrack(polling: [{ nil }, { pausedSpotify }])?.source == .spotify)
        #expect(NowPlayingService.preferredTrack(polling: [{ nil }, { nil }]) == nil)
    }

    @Test func pausedUpdateDoesNotReplaceAnotherPlayingSource() {
        let spotify = track(.spotify, playing: true)
        #expect(!NowPlayingService.canShow(.music, isPlaying: false, over: spotify))
        #expect(NowPlayingService.canShow(.music, isPlaying: true, over: spotify))
        #expect(NowPlayingService.canShow(.spotify, isPlaying: false, over: spotify))
        #expect(NowPlayingService.canShow(.music, isPlaying: false, over: track(.spotify, playing: false)))
        #expect(NowPlayingService.canShow(.music, isPlaying: false, over: nil))
    }

    @Test func mediaChangeAnimatesOnlyWhileCollapsed() {
        #expect(NotchViewModel.mediaChangeAnimation(hasMedia: true, isExpanded: false, reduceMotion: false) != nil)
        #expect(NotchViewModel.mediaChangeAnimation(hasMedia: false, isExpanded: false, reduceMotion: true) != nil)
        #expect(NotchViewModel.mediaChangeAnimation(hasMedia: true, isExpanded: true, reduceMotion: false) == nil)
    }

    // MARK: - Settings popup

    private let notchedGeometry = NotchGeometry(
        frameWidth: 1512, safeTop: 32, leftAuxWidth: 663, rightAuxWidth: 663, menuBarHeight: 33,
        screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982)
    )

    @Test func settingsKeepTheIslandOpen() {
        let open = NotchPresentation.resolve(hasMedia: true, isHovering: false, isPinned: false, isShowingSettings: true)
        #expect(open == .expanded(pinned: false))
    }

    @Test func settingsPopupHangsBelowTheIsland() {
        let island = notchedGeometry.islandScreenRect(for: notchedGeometry.expandedSize)
        let popup = notchedGeometry.settingsScreenRect(height: 200)
        #expect(popup.maxY == island.minY - NotchGeometry.settingsGap)
        #expect(popup.maxX == island.maxX - NotchGeometry.expandedShoulder)
        #expect(popup.minX > island.minX)
    }

    @Test func tallestSettingsPopupFitsThePanel() throws {
        let release = try #require(AppRelease(json: releaseJSON(tag: "v1.0.10")))
        let view = SettingsView(
            update: .failed(release),
            opensAtLogin: .constant(false), loginWasRefused: true, staysOpen: .constant(true),
            musicApps: [], musicApp: .constant(nil), chooseOtherMusicApp: {},
            showsCalendar: .constant(true), calendarWasRefused: true,
            browsersToSetUp: BrowserKind.allCases,
            installUpdate: {}, openDownloadPage: {}, quit: {}
        )
        let height = NSHostingView(rootView: view).fittingSize.height
        #expect(height > 200)
        #expect(height <= NotchGeometry.settingsMaxHeight, "needs \(height)")
    }

    // MARK: - Updates

    private func releaseJSON(tag: String, assets: [String] = ["NotchIsland.pkg", "NotchIsland.dmg"]) -> Data {
        let list = assets.map { #"{"name": "\#($0)", "size": 1, "browser_download_url": "https://example.com/\#($0)"}"# }
        return Data(#"{"tag_name": "\#(tag)", "draft": false, "assets": [\#(list.joined(separator: ","))]}"#.utf8)
    }

    @Test func releaseUsesTheDiskImage() {
        let release = AppRelease(json: releaseJSON(tag: "v1.0.3"))
        #expect(release?.version == "1.0.3")
        #expect(release?.diskImage.absoluteString == "https://example.com/NotchIsland.dmg")
        #expect(AppRelease(json: releaseJSON(tag: "v1.0.3", assets: ["NotchIsland.pkg"])) == nil)
        #expect(AppRelease(json: Data(#"{"message": "API rate limit exceeded"}"#.utf8)) == nil)
    }

    @Test(arguments: [("1.0.2", false), ("1.0.1", false), ("1.0.3", true), ("1.0.10", true), ("1.1", true), ("2.0.0", true)])
    func onlyNewerVersionsAreOffered(version: String, isOffered: Bool) throws {
        let release = try #require(AppRelease(json: releaseJSON(tag: "v\(version)")))
        #expect(release.isNewer(than: "1.0.2") == isOffered)
    }

    @Test func updateFromAnotherSignerIsRefused() {
        #expect(throws: UpdateInstaller.Failure.self) {
            try UpdateInstaller.requireSameSigner(URL(fileURLWithPath: "/System/Applications/Calculator.app"))
        }
    }
}
