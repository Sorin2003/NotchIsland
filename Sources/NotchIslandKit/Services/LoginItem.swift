import Observation
import os
import ServiceManagement

/// Whether macOS opens NotchIsland at login. People can also change this in System Settings.
@Observable
final class LoginItem {
    private(set) var isEnabled = SMAppService.mainApp.status == .enabled

    private let logger = Logger(subsystem: "com.sorin.NotchIsland", category: "LoginItem")

    func refresh() {
        isEnabled = SMAppService.mainApp.status == .enabled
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
        // Turned off in System Settings before, so only the person can turn it back on there.
        if enabled, SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
