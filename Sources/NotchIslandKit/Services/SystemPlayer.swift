import Foundation

/// The app that macOS sends play, pause and skip to, the one in Control Center.
struct SystemPlayer {
    var exists: () async -> Bool
    var send: (MediaCommand) -> Bool
    var seek: (Double) -> Void

    static let shared = SystemPlayer(exists: hasPlayer, send: { $0.send() }, seek: { MediaCommand.seek(to: $0) })

    private typealias Request = @convention(c) (
        AnyClass, Selector, AnyObject, @escaping @convention(block) (AnyObject?, NSError?) -> Void
    ) -> Void

    /// macOS opens Apple Music when it gets a play command and no app has anything to play.
    ///
    /// True when macOS does not say, so the commands keep working if this private class changes.
    private nonisolated static func hasPlayer() async -> Bool {
        let method = NSSelectorFromString("performRequest:withCompletion:")
        guard Bundle(path: "/System/Library/PrivateFrameworks/MediaRemote.framework")?.load() == true,
              let controller: AnyClass = NSClassFromString("MRNowPlayingController"),
              let implementation = class_getClassMethod(controller, method).map(method_getImplementation),
              let request = playbackStateRequest()
        else { return true }

        let noPlayer = 35
        return await withCheckedContinuation { continuation in
            unsafeBitCast(implementation, to: Request.self)(controller, method, request) { _, error in
                continuation.resume(returning: error?.code != noPlayer)
            }
        }
    }

    private nonisolated static func playbackStateRequest() -> NSObject? {
        let make = NSSelectorFromString("initWithDestination:")
        guard let destinations = NSClassFromString("MRDestination") as? NSObject.Type,
              let configurations = NSClassFromString("MRNowPlayingControllerConfiguration") as? NSObject.Type,
              destinations.responds(to: NSSelectorFromString("localDestination")),
              configurations.instancesRespond(to: make),
              configurations.instancesRespond(to: NSSelectorFromString("setRequestPlaybackState:")),
              let destination = destinations.perform(NSSelectorFromString("localDestination"))?.takeUnretainedValue(),
              let blank = configurations.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue(),
              // The initializer takes over the reference from alloc and returns its own.
              let request = blank.perform(make, with: destination)?.takeRetainedValue() as? NSObject
        else { return nil }
        request.setValue(true, forKey: "requestPlaybackState")
        return request
    }
}
