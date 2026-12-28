import Observation
import os
import ServiceManagement

/// Whether macOS opens NotchIsland at login. People can also change this in System Settings.
@Observable
final class LoginItem {
    private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    /// macOS keeps one login entry per app, and refuses a copy that is both somewhere else
    /// and signed differently from the one it knows.
    private(set) var wasRefused = false

    private let logger = Logger(subsystem: "com.sorin.NotchIsland", category: "LoginItem")

    func refresh() {
        isEnabled = SMAppService.mainApp.status == .enabled
        wasRefused = false
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            logger.error("Login item: \(error.localizedDescription, privacy: .public)")
        }
        refresh()
        guard enabled, !isEnabled else { return }
        if SMAppService.mainApp.status == .requiresApproval {
            // Turned off in System Settings before, so only the person can turn it back on there.
            SMAppService.openSystemSettingsLoginItems()
        } else {
            wasRefused = true
        }
    }
}
