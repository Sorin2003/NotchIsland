import Foundation

nonisolated struct BrowserMediaPayload: Decodable, Equatable, Sendable {
    var t: String
    var a: String
    var al: String
    var p: Bool
    var c: Double
    var d: Double
    var art: String
    var u: String
}

nonisolated struct BrowserTabLocator: Equatable, Sendable {
    let kind: BrowserKind
    /// Scripting id of the window. Unlike its index, it survives window reordering.
    let windowID: String
    /// 1-based position inside the window when last scanned.
    let tab: Int
    /// Permanent tab id. Chromium browsers have one, Safari does not.
    let tabID: String?
    /// Address when last scanned, used to find the tab again when there is no `tabID`.
    let url: String

    func isSameTab(as other: BrowserTabLocator) -> Bool {
        guard kind == other.kind else { return false }
        if let tabID, let otherID = other.tabID { return tabID == otherID }
        return windowID == other.windowID && tab == other.tab
    }
}

nonisolated struct BrowserMediaCandidate: Equatable, Sendable {
    let locator: BrowserTabLocator
    var payload: BrowserMediaPayload
    let isActiveTab: Bool
    let hasJSControl: Bool
}

nonisolated enum BrowserScanResult: Equatable, Sendable {
    case scanned(candidates: [BrowserMediaCandidate], jsDisabled: Bool)
    case notPermitted
    case failed
}

nonisolated struct YouTubeOEmbed: Decodable, Sendable {
    let title: String
    let author_name: String
    let thumbnail_url: String?
}

nonisolated enum BrowserMedia {
    /// The tab that plays a title from Control Center. Tab titles often add the name of the site.
    static func tab(playing title: String, among candidates: [BrowserMediaCandidate]) -> BrowserTabLocator? {
        let named = candidates.filter {
            !title.isEmpty && !$0.payload.t.isEmpty
                && ($0.payload.t.localizedCaseInsensitiveContains(title) || title.localizedCaseInsensitiveContains($0.payload.t))
        }
        return (named.first { $0.payload.p } ?? named.first ?? candidates.first { $0.payload.p })?.locator
    }

    enum ControlAction {
        case togglePlayPause
        case seek(seconds: Double)
        case previous
        case next
    }

    static let scanJavaScript: String =
        "(function(){var m=Array.from(document.querySelectorAll('video,audio')).filter(function(e){return e.duration>0||!e.paused;});if(!m.length)return '';var v=m.find(function(e){return !e.paused;})||m[0];var md=navigator.mediaSession&&navigator.mediaSession.metadata;var art='';if(md&&md.artwork&&md.artwork.length){art=md.artwork[md.artwork.length-1].src;}return JSON.stringify({t:(md&&md.title)||document.title||'',a:(md&&md.artist)||location.hostname.replace('www.',''),al:(md&&md.album)||'',p:!v.paused,c:v.currentTime||0,d:isFinite(v.duration)?v.duration:0,art:art||'',u:location.href});})()"

    static func controlJavaScript(for action: ControlAction) -> String {
        let prefix = "(function(){var m=Array.from(document.querySelectorAll('video,audio'));if(!m.length)return;var v=m.find(function(e){return !e.paused;})||m.find(function(e){return e.duration>0;})||m[0];"
        let body: String
        switch action {
        case .togglePlayPause:
            body = "if(v.paused){v.play();}else{v.pause();}"
        case .seek(let seconds):
            let clamped = max(0, seconds.isFinite ? seconds : 0)
            let formatted = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), clamped)
            body = "v.currentTime=\(formatted);"
        case .previous:
            body = "v.currentTime=0;"
        case .next:
            body = "var b=document.querySelector('.ytp-next-button');if(b){b.click();}"
        }
        return prefix + body + "})()"
    }

    private static func validateEmbeddedJS(_ js: String) -> String {
        assert(!js.contains("\"") && !js.contains("\\"), "Embedded JS must not contain double quotes or backslashes")
        return js
    }

    static func scanScript(for kind: BrowserKind) -> String {
        let js = validateEmbeddedJS(scanJavaScript)

        if kind.isSafari {
            return [
                "tell application \"Safari\"",
                "set out to \"\"",
                "set topErr to \"\"",
                "set jsEnabled to true",
                "set jsDisabledFlag to \"0\"",
                "set sep to character id 9",
                "try",
                "set winCount to count of windows",
                "repeat with w from 1 to winCount",
                "set winID to \"\"",
                "try",
                "set winID to id of window w as text",
                "end try",
                "set curTab to missing value",
                "try",
                "set curTab to current tab of window w",
                "end try",
                "repeat with t from 1 to (count of tabs of window w)",
                "try",
                "set theTab to tab t of window w",
                "set theURL to \"\"",
                "set theTitle to \"\"",
                "try",
                "set theURL to URL of theTab",
                "end try",
                "try",
                "set theTitle to name of theTab",
                "end try",
                "if theURL is missing value then set theURL to \"\"",
                "if theTitle is missing value then set theTitle to \"\"",
                "set isAct to \"0\"",
                "if curTab is not missing value and theTab is curTab then set isAct to \"1\"",
                "set gotJS to false",
                "if jsEnabled and (theURL starts with \"http://\" or theURL starts with \"https://\") then",
                "try",
                "set r to do JavaScript \"\(js)\" in theTab",
                "if r is not missing value and r is not \"\" then",
                "set out to out & \"JS\" & sep & winID & sep & \"\" & sep & t & sep & isAct & sep & theURL & sep & r & linefeed",
                "set gotJS to true",
                "end if",
                "on error jsErr",
                "if jsErr contains \"Apple Events\" or jsErr contains \"AppleScript\" then",
                "set jsEnabled to false",
                "set jsDisabledFlag to \"1\"",
                "end if",
                "end try",
                "end if",
                "if (not gotJS) and theURL is not \"\" then",
                "set out to out & \"TAB\" & sep & winID & sep & \"\" & sep & t & sep & isAct & sep & theURL & sep & theTitle & linefeed",
                "end if",
                "end try",
                "end repeat",
                "end repeat",
                "on error e",
                "set topErr to e",
                "end try",
                "if out is \"\" and topErr is not \"\" then return \"ERR|\" & topErr",
                "return \"META\" & sep & jsDisabledFlag & linefeed & out",
                "end tell"
            ].joined(separator: "\n")
        }

        // Without JavaScript every tab is reported by address and title only.
        let readMedia = !kind.supportsJavaScript ? [] : [
            "if jsEnabled and (theURL starts with \"http://\" or theURL starts with \"https://\") then",
            "try",
            "set r to execute theTab javascript \"\(js)\"",
            "if r is not missing value and r is not \"\" then",
            "set out to out & \"JS\" & sep & winID & sep & tabID & sep & t & sep & isAct & sep & theURL & sep & r & linefeed",
            "set gotJS to true",
            "end if",
            "on error jsErr",
            "if jsErr contains \"Apple Events\" or jsErr contains \"AppleScript\" then",
            "set jsEnabled to false",
            "set jsDisabledFlag to \"1\"",
            "end if",
            "end try",
            "end if"
        ]

        return ([
            "tell application \"\(kind.appName)\"",
            "set out to \"\"",
            "set topErr to \"\"",
            "set jsEnabled to true",
            "set jsDisabledFlag to \"0\"",
            "set sep to character id 9",
            "try",
            "set winCount to count of windows",
            "repeat with w from 1 to winCount",
            "set winID to \"\"",
            "try",
            "set winID to id of window w as text",
            "end try",
            "set actIdx to 0",
            "try",
            "set actIdx to active tab index of window w",
            "end try",
            "repeat with t from 1 to (count of tabs of window w)",
            "try",
            "set theTab to tab t of window w",
            "set tabID to \"\"",
            "try",
            "set tabID to id of theTab as text",
            "end try",
            "set theURL to \"\"",
            "set theTitle to \"\"",
            "try",
            "set theURL to URL of theTab",
            "end try",
            "try",
            "set theTitle to title of theTab",
            "end try",
            "if theURL is missing value then set theURL to \"\"",
            "if theTitle is missing value then set theTitle to \"\"",
            "set isAct to \"0\"",
            "if t is actIdx then set isAct to \"1\"",
            "set gotJS to false"
        ] + readMedia + [
            "if (not gotJS) and theURL is not \"\" then",
            "set out to out & \"TAB\" & sep & winID & sep & tabID & sep & t & sep & isAct & sep & theURL & sep & theTitle & linefeed",
            "end if",
            "end try",
            "end repeat",
            "end repeat",
            "on error e",
            "set topErr to e",
            "end try",
            "if out is \"\" and topErr is not \"\" then return \"ERR|\" & topErr",
            "return \"META\" & sep & jsDisabledFlag & linefeed & out",
            "end tell"
        ]).joined(separator: "\n")
    }

    /// Quotes a value for use inside an AppleScript. URLs come from web pages, so they are untrusted.
    static func appleScriptLiteral(_ value: String) -> String {
        let escaped = value
            .components(separatedBy: .newlines).joined()
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    /// "https://host/" for a web address, used to recognise a tab whose page moved on by itself.
    private static func originPrefix(of urlString: String) -> String? {
        guard let components = URLComponents(string: urlString),
              let scheme = components.scheme, let host = components.host, !host.isEmpty else { return nil }
        let port = components.port.map { ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(port)/"
    }

    /// Sets `foundW` / `foundT` to where the tab is right now, or leaves them at 0.
    /// With a tab id the match is exact. Without one, in order of preference: same place and
    /// address, same address elsewhere, same place and site.
    static func locateTabLines(for locator: BrowserTabLocator) -> [String] {
        var lines = [
            "set foundW to 0",
            "set foundT to 0",
            "set best to 0",
            "considering case",
            "repeat with w from 1 to (count of windows)",
            "try"
        ]
        if let tabID = locator.tabID {
            lines += [
                "set tabKeys to id of tabs of window w",
                "repeat with t from 1 to (count of tabKeys)",
                "set rank to 0",
                "if ((item t of tabKeys) as text) is \(appleScriptLiteral(tabID)) then set rank to 3"
            ]
        } else {
            let url = appleScriptLiteral(locator.url)
            lines += [
                "set isHome to ((id of window w) as text) is \(appleScriptLiteral(locator.windowID))",
                "set tabKeys to URL of tabs of window w",
                "repeat with t from 1 to (count of tabKeys)",
                "set rank to 0",
                "set tabKey to item t of tabKeys",
                "if tabKey is not missing value then",
                "set isPlace to isHome and t is \(locator.tab)"
            ]
            if let origin = originPrefix(of: locator.url) {
                lines.append("if isPlace and tabKey starts with \(appleScriptLiteral(origin)) then set rank to 1")
            }
            lines += [
                "if tabKey is \(url) then set rank to 2",
                "if isPlace and tabKey is \(url) then set rank to 3",
                "end if"
            ]
        }
        lines += [
            "if rank > best then",
            "set best to rank",
            "set foundW to w",
            "set foundT to t",
            "end if",
            "if best is 3 then exit repeat",
            "end repeat",
            "end try",
            "if best is 3 then exit repeat",
            "end repeat",
            "end considering"
        ]
        return lines
    }

    static func tabScript(for locator: BrowserTabLocator, action: ControlAction) -> String {
        assert(locator.kind.supportsJavaScript, "\(locator.kind.appName) cannot run JavaScript; use MediaCommand")
        let js = validateEmbeddedJS(controlJavaScript(for: action))
        let command = locator.kind.isSafari
            ? "do JavaScript \"\(js)\" in tab foundT of window foundW"
            : "execute (tab foundT of window foundW) javascript \"\(js)\""
        return (
            ["tell application \"\(locator.kind.appName)\""]
                + locateTabLines(for: locator)
                + ["if foundW is not 0 then", command, "end if", "end tell"]
        ).joined(separator: "\n")
    }

    static func focusScript(for locator: BrowserTabLocator) -> String {
        let selectTab = locator.kind.isSafari
            ? "set current tab of window foundW to tab foundT of window foundW"
            : "set active tab index of window foundW to foundT"
        return (
            ["tell application \"\(locator.kind.appName)\""]
                + locateTabLines(for: locator)
                + ["if foundW is not 0 then", selectTab, "set index of window foundW to 1", "end if", "activate", "end tell"]
        ).joined(separator: "\n")
    }

    static func youTubeVideoID(from urlString: String) -> String? {
        guard let components = URLComponents(string: urlString),
              let host = components.host?.lowercased() else {
            return nil
        }

        if host == "youtu.be" {
            let id = components.path
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                .split(separator: "/")
                .first
                .map(String.init)
            return (id?.isEmpty == false) ? id : nil
        }

        guard host == "youtube.com" || host.hasSuffix(".youtube.com") else {
            return nil
        }

        let path = components.path
        if path == "/watch" || path.hasPrefix("/watch/") {
            let id = components.queryItems?.first(where: { $0.name == "v" })?.value
            return (id?.isEmpty == false) ? id : nil
        }

        for prefix in ["/shorts/", "/live/"] {
            if path.hasPrefix(prefix) {
                let remainder = path.dropFirst(prefix.count)
                let id = remainder.split(separator: "/").first.map(String.init)
                return (id?.isEmpty == false) ? id : nil
            }
        }

        return nil
    }

    static func cleanTabTitle(_ raw: String) -> String {
        var result = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip leading unread count like "(320) "
        if result.hasPrefix("("),
           let closeIndex = result.firstIndex(of: ")") {
            let inside = result[result.index(after: result.startIndex)..<closeIndex]
            let afterParen = result.index(after: closeIndex)
            if !inside.isEmpty,
               inside.allSatisfy(\.isNumber),
               afterParen < result.endIndex,
               result[afterParen].isWhitespace {
                result = result[afterParen...].trimmingCharacters(in: .whitespaces)
            }
        }

        let suffixes = [
            " - YouTube Music",
            " - YouTube",
            " | YouTube",
            " - Twitch",
            " on Vimeo"
        ]
        let lower = result.lowercased()
        for suffix in suffixes {
            if lower.hasSuffix(suffix.lowercased()), result.count > suffix.count {
                result = String(result.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
        }

        return result
    }

    static func isRecognizedMediaURL(_ urlString: String) -> Bool {
        if youTubeVideoID(from: urlString) != nil {
            return true
        }
        guard let components = URLComponents(string: urlString),
              let host = components.host?.lowercased() else {
            return false
        }

        let segments = components.path
            .split(separator: "/")
            .map(String.init)

        if host == "vimeo.com" || host == "www.vimeo.com" {
            return segments.first.map { !$0.isEmpty && $0.allSatisfy(\.isNumber) } ?? false
        }

        if host == "twitch.tv" || host == "www.twitch.tv" {
            guard let first = segments.first?.lowercased(), !first.isEmpty else { return false }
            let nonChannel: Set<String> = ["directory", "settings", "subscriptions", "inventory", "wallet", "downloads", "jobs"]
            return !nonChannel.contains(first)
        }

        if host == "netflix.com" || host == "www.netflix.com" {
            return components.path.hasPrefix("/watch")
        }

        if host == "soundcloud.com" || host == "www.soundcloud.com" {
            return segments.count >= 2
        }

        return false
    }

    static func hostDisplayName(from urlString: String) -> String {
        guard let components = URLComponents(string: urlString),
              let host = components.host?.lowercased() else {
            return ""
        }
        if host == "music.youtube.com" {
            return "YouTube Music"
        }
        if host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be" {
            return "YouTube"
        }
        if host.hasPrefix("www.") {
            return String(host.dropFirst(4))
        }
        return host
    }

    static func parse(
        kind: BrowserKind,
        stdout: String,
        stderr: String,
        status: Int32,
        browserIsPlayingAudio: Bool = false
    ) -> BrowserScanResult {
        if stdout.hasPrefix("ERR|") {
            let message = String(stdout.dropFirst(4))
            return classifyError(message)
        }
        if !stderr.isEmpty {
            let classified = classifyError(stderr)
            if classified != .failed || status != 0 {
                return classified
            }
        }
        if status != 0 && stdout.isEmpty {
            return .failed
        }

        let decoder = JSONDecoder()
        var jsDisabled = false
        var jsCandidates: [BrowserMediaCandidate] = []
        var tabCandidates: [BrowserMediaCandidate] = []

        let lines = stdout.split(whereSeparator: \.isNewline)

        for rawLine in lines {
            if rawLine.hasPrefix("META\t") {
                let flag = rawLine.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if flag == "1" {
                    jsDisabled = true
                }
                continue
            }

            // Kind, window id, tab id (empty in Safari), tab index, active flag, address, then JSON or title.
            let parts = rawLine.split(separator: "\t", maxSplits: 6, omittingEmptySubsequences: false)
            guard parts.count == 7, !parts[1].isEmpty, let tabIndex = Int(parts[3]) else { continue }
            let url = String(parts[5])
            let isActive = parts[4] == "1"
            let locator = BrowserTabLocator(
                kind: kind,
                windowID: String(parts[1]),
                tab: tabIndex,
                tabID: parts[2].isEmpty ? nil : String(parts[2]),
                url: url
            )

            if parts[0] == "JS" {
                guard var payload = try? decoder.decode(BrowserMediaPayload.self, from: Data(parts[6].utf8)) else {
                    continue
                }
                payload.t = cleanTabTitle(payload.t)
                jsCandidates.append(
                    BrowserMediaCandidate(locator: locator, payload: payload, isActiveTab: isActive, hasJSControl: true)
                )
            } else if parts[0] == "TAB" {
                let recognized = isRecognizedMediaURL(url)
                let activePlayingFallback = browserIsPlayingAudio && isActive && (url.hasPrefix("http://") || url.hasPrefix("https://"))
                guard recognized || activePlayingFallback else { continue }

                let cleanedTitle = cleanTabTitle(String(parts[6]))
                let payload = BrowserMediaPayload(
                    t: cleanedTitle.isEmpty ? kind.shortName : cleanedTitle,
                    a: hostDisplayName(from: url),
                    al: "",
                    p: false,
                    c: 0,
                    d: 0,
                    art: "",
                    u: url
                )
                tabCandidates.append(
                    BrowserMediaCandidate(locator: locator, payload: payload, isActiveTab: isActive, hasJSControl: false)
                )
            }
        }

        if browserIsPlayingAudio && !tabCandidates.isEmpty {
            if let activeIndex = tabCandidates.firstIndex(where: { $0.isActiveTab }) {
                tabCandidates[activeIndex].payload.p = true
            } else {
                tabCandidates[0].payload.p = true
            }
        }

        return .scanned(candidates: jsCandidates + tabCandidates, jsDisabled: jsDisabled)
    }

    private static func classifyError(_ message: String) -> BrowserScanResult {
        let lower = message.lowercased()
        if lower.contains("-1743") || lower.contains("not allowed") || lower.contains("not authorized") {
            return .notPermitted
        }
        return .failed
    }

    static func artworkURL(for payload: BrowserMediaPayload) -> URL? {
        if payload.art.hasPrefix("http://") || payload.art.hasPrefix("https://"),
           let url = URL(string: payload.art) {
            return url
        }

        if let videoID = youTubeVideoID(from: payload.u) {
            return URL(string: "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg")
        }

        return nil
    }

    static func oEmbedURL(forVideoID id: String) -> URL? {
        guard !id.isEmpty else { return nil }
        return URL(string: "https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=\(id)&format=json")
    }
}

nonisolated struct ManualPlaybackOverride: Equatable, Sendable {
    let locator: BrowserTabLocator
    let expectedPlaying: Bool
    let expiresAt: Date

    func resolve(reportedPlaying: Bool, now: Date) -> (effectivePlaying: Bool, keepOverride: Bool) {
        if reportedPlaying == expectedPlaying || now >= expiresAt {
            return (reportedPlaying, false)
        }
        return (expectedPlaying, true)
    }
}
