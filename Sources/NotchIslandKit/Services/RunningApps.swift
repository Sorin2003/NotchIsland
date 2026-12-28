import AppKit

enum RunningApps {
    /// Process ids of the running copies of an app.
    ///
    /// Filters the full list on purpose. In this app on macOS 27.3,
    /// `NSRunningApplication.runningApplications(withBundleIdentifier:)` returned nothing for Opera
    /// in most calls while Opera was running, so its tabs were almost never scanned.
    static func processIDs(bundleIdentifier: String) -> Set<pid_t> {
        Set(
            NSWorkspace.shared.runningApplications
                .filter { $0.bundleIdentifier == bundleIdentifier && !$0.isTerminated }
                .map(\.processIdentifier)
        )
    }

    static func isRunning(bundleIdentifier: String) -> Bool {
        !processIDs(bundleIdentifier: bundleIdentifier).isEmpty
    }
}
