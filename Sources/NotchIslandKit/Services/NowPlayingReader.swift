import Foundation

/// What macOS shows as playing in Control Center.
nonisolated struct SystemTrack: Decodable, Equatable, Sendable {
    var title: String
    var artist: String
    var album: String
    /// Zero when there is no end, as in a live stream.
    var duration: Double
    var position: Double
    var rate: Double
    var isPlaying: Bool
    /// Safari plays media in a helper, so its own identifier is in `parentApp`.
    var app: String
    var parentApp: String
    var appName: String
    /// Only sent when it changes.
    var artwork: Data?
}

nonisolated enum SystemPlayerState: Equatable, Sendable {
    case nothing
    case track(SystemTrack)
    /// macOS does not let us read this, so the apps have to be asked one by one.
    case refused

    private struct Line: Decodable {
        let track: SystemTrack?
        let refused: Bool?
    }

    init?(line: Data) {
        guard let line = try? JSONDecoder().decode(Line.self, from: line) else { return nil }
        if line.refused == true {
            self = .refused
        } else if let track = line.track {
            self = .track(track)
        } else {
            self = .nothing
        }
    }
}

/// Follows the player in Control Center.
///
/// Since macOS 15.4 only programs signed by Apple may read it. `osascript` is one, so a small script
/// runs in it and prints a line for every change. The classes it uses are private: a later macOS may
/// remove them or refuse this too, and then the state is `.refused`.
final class NowPlayingReader {
    var onChange: (SystemPlayerState) -> Void = { _ in }

    private let script: String
    private var task: Task<Void, Never>?
    private var process: Process?

    init(script: String = NowPlayingReader.script) {
        self.script = script
    }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                let started = ContinuousClock.now
                await self?.runOnce()
                guard self != nil, !Task.isCancelled else { return }
                // The script ends by itself once in a while; ending at once means it does not work.
                failures = started.duration(to: .now) < .seconds(5) ? failures + 1 : 0
                if failures == 3 { self?.onChange(.refused) }
                try? await Task.sleep(for: failures < 3 ? .milliseconds(200) : .seconds(600))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        process?.terminate()
        process = nil
    }

    private func runOnce() async {
        guard let (process, chunks) = try? Self.launch(script) else { return }
        self.process = process
        var unread = Data()
        for await chunk in chunks {
            // Artwork makes a line longer than what a pipe hands over at once.
            unread.append(chunk)
            while let end = unread.firstIndex(of: UInt8(ascii: "\n")) {
                if let state = SystemPlayerState(line: unread[..<end]) { onChange(state) }
                unread = Data(unread[(end + 1)...])
            }
        }
        process.terminate()
    }

    private nonisolated static func launch(_ script: String) throws -> (Process, AsyncStream<Data>) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        let chunks = AsyncStream<Data> { continuation in
            output.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    continuation.finish()
                } else {
                    continuation.yield(data)
                }
            }
        }
        try process.run()
        return (process, chunks)
    }

    /// Ends after an hour, because the script host slowly collects memory, and when NotchIsland is gone.
    static let script = #"""
    ObjC.import("Foundation");
    ObjC.bindFunction("getppid", ["int", []]);
    function run() {
        const output = $.NSFileHandle.fileHandleWithStandardOutput;
        const say = line => output.writeData($(JSON.stringify(line) + "\n").dataUsingEncoding($.NSUTF8StringEncoding));
        const wait = seconds => $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(seconds));
        const text = value => ObjC.unwrap(value) || "";
        const number = value => Number.isFinite(value) ? value : 0;

        $.NSBundle.bundleWithPath("/System/Library/PrivateFrameworks/MediaRemote.framework").load;
        const find = name => $.NSClassFromString(name);
        const request = find("MRPlaybackQueueRequest").alloc.initWithRange({ location: 0, length: 1 });
        request.includeMetadata = true;
        request.artworkWidth = 300;
        request.artworkHeight = 300;
        const configuration = find("MRNowPlayingControllerConfiguration").alloc.initWithDestination(find("MRDestination").localDestination);
        configuration.requestPlaybackState = true;
        configuration.requestClientProperties = true;
        configuration.requestPlaybackQueue = true;
        configuration.playbackQueueRequest = request;
        const controller = find("MRNowPlayingController").alloc.initWithConfiguration(configuration);
        controller.beginLoadingUpdates;

        const noPlayer = 35, playing = 1, stopped = 3;
        const end = Date.now() + 3600 * 1000;
        let last = null, lastArtwork = null, refusals = 0;

        while (Date.now() < end && $.getppid() !== 1) {
            wait(0.5);
            const response = controller.response;
            if (response.isNil()) {
                const error = controller.lastError;
                if (error.isNil()) continue;
                refusals = error.code === noPlayer ? 0 : refusals + 1;
                const state = refusals === 0 ? "nothing" : refusals < 4 ? last : "refused";
                if (state !== last) say(state === "refused" ? { refused: true } : {});
                last = state;
                lastArtwork = null;
                continue;
            }
            refusals = 0;

            const items = response.playbackQueue.isNil() ? null : response.playbackQueue.contentItems;
            const state = response.playbackState;
            if (!items || items.isNil() || items.count === 0 || state === stopped) {
                if (last !== "nothing") say({});
                last = "nothing";
                lastArtwork = null;
                continue;
            }
            const item = items.objectAtIndex(0), data = item.metadata, client = response.playerPath.client;
            const track = {
                title: text(data.title), artist: text(data.trackArtistName), album: text(data.albumName),
                duration: number(data.duration), position: 0, rate: number(data.playbackRate),
                isPlaying: state === playing || (state !== 2 && data.playbackRate > 0),
                app: text(client.bundleIdentifier), parentApp: text(client.parentApplicationBundleIdentifier),
                appName: text(client.displayName)
            };
            const image = item.artwork.isNil() ? $() : item.artwork.imageData;
            const artwork = image.isNil() ? null : [track.app, track.title, track.artist, track.album, image.length].join("\n");
            const now = JSON.stringify(track) + data.elapsedTime + " " + data.elapsedTimeTimestamp;
            if (now === last && artwork === lastArtwork) continue;

            track.position = number(data.calculatedPlaybackPosition);
            if (artwork && artwork !== lastArtwork) track.artwork = text(image.base64EncodedStringWithOptions(0));
            say({ track: track });
            last = now;
            lastArtwork = artwork;
        }
    }
    """#
}
