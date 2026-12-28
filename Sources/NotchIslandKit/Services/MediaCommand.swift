import Foundation
import os

/// Play, pause, skip and seek for whichever app macOS considers the current player, like Control Center.
///
/// Posting media key events would do the same, but needs Accessibility, which lets an app control the
/// whole Mac. This needs no permission. The framework is private, so a later macOS may stop accepting it.
enum MediaCommand: Int32 {
    case play = 0
    case pause = 1
    case next = 4
    case previous = 5

    private typealias SendFunction = @convention(c) (Int32, CFDictionary?) -> Bool
    private typealias SeekFunction = @convention(c) (Double) -> Void

    private static let logger = Logger(subsystem: "com.sorin.NotchIsland", category: "MediaCommand")

    private static let sendFunction = symbol("MRMediaRemoteSendCommand").map { unsafeBitCast($0, to: SendFunction.self) }
    private static let seekFunction = symbol("MRMediaRemoteSetElapsedTime").map { unsafeBitCast($0, to: SeekFunction.self) }

    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)
            .flatMap { dlsym($0, name) }
    }

    static func seek(to seconds: Double) {
        seekFunction?(seconds)
    }

    /// False when macOS did not take the command.
    @discardableResult
    func send() -> Bool {
        let accepted = Self.sendFunction?(rawValue, nil) ?? false
        if !accepted {
            Self.logger.error("macOS did not take media command \(rawValue, privacy: .public)")
        }
        return accepted
    }
}
