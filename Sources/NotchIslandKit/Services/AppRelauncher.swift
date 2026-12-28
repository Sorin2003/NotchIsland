import AppKit

enum AppRelauncher {
    /// Opens the app at the same place again once this copy has quit.
    static func relaunch() {
        let appPath = Bundle.main.bundlePath
        guard appPath.hasSuffix(".app") else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 0.35 && open -n \"$1\"", "_", appPath]
        try? process.run()
        NSApp.terminate(nil)
    }
}
