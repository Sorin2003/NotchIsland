import AppKit
import ApplicationServices
import CoreGraphics
import IOKit
import IOKit.hidsystem
import os

enum MediaKeySender {
    static let playPause: Int32 = NX_KEYTYPE_PLAY    // 16
    static let next: Int32 = NX_KEYTYPE_FAST         // 19
    static let previous: Int32 = NX_KEYTYPE_REWIND   // 20

    private static let logger = Logger(subsystem: "com.sorin.NotchIsland", category: "MediaKey")

    static var hasPermission: Bool {
        AXIsProcessTrusted() && CGPreflightPostEventAccess()
    }

    static var needsRelaunchForPermission: Bool {
        AXIsProcessTrusted() && !CGPreflightPostEventAccess()
    }

    static func relaunchCurrentApp() {
        let appPath = Bundle.main.bundlePath
        guard appPath.hasSuffix(".app") else { return }
        logger.notice("Accessibility granted; relaunching \(appPath, privacy: .public) to refresh PostEvent access")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 0.35 && open -n \"$1\"", "_", appPath]
        try? process.run()
        NSApp.terminate(nil)
    }

    static func promptForPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        _ = CGRequestPostEventAccess()
    }

    static func openAccessibilitySettings() {
        promptForPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @discardableResult
    static func send(_ keyCode: Int32, promptIfNeeded: Bool = true) -> Bool {
        guard hasPermission else {
            logger.notice("Media key blocked: AX=\(AXIsProcessTrusted(), privacy: .public) PostEvent=\(CGPreflightPostEventAccess(), privacy: .public)")
            if needsRelaunchForPermission {
                relaunchCurrentApp()
                return false
            }
            if promptIfNeeded {
                openAccessibilitySettings()
            }
            return false
        }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }

        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else {
            return false
        }
        defer { IOServiceClose(connect) }

        let downOK = post(connect: connect, keyCode: keyCode, keyDown: true) == KERN_SUCCESS
        let upOK = post(connect: connect, keyCode: keyCode, keyDown: false) == KERN_SUCCESS
        logger.debug("IOHIDPostEvent key=\(keyCode, privacy: .public) downOK=\(downOK, privacy: .public) upOK=\(upOK, privacy: .public)")
        return downOK && upOK
    }

    private static func post(connect: io_connect_t, keyCode: Int32, keyDown: Bool) -> kern_return_t {
        var event = NXEventData()
        event.compound.subType = Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS)
        let state: Int32 = keyDown ? 0xa : 0xb
        event.compound.misc.L.0 = (keyCode << 16) | (state << 8)
        let loc = IOGPoint(x: 0, y: 0)
        return IOHIDPostEvent(connect, UInt32(NX_SYSDEFINED), loc, &event, UInt32(kNXEventDataVersion), 0, 0)
    }
}
