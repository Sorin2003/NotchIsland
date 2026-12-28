import AppKit
import os
import ServiceManagement
import SwiftUI

public enum NotchIslandMain {
    public static func run() {
        NotchIslandApp.main()
    }
}

@Observable
final class AppState {
    let mediaService = NowPlayingService()
    let viewModel: NotchViewModel
    var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)
    private var windowController: NotchWindowController?
    private let logger = Logger(subsystem: "com.sorin.NotchIsland", category: "App")

    init() {
        let screen = NotchGeometry.laptopScreen()
        let geometry = screen.map { NotchGeometry.from(screen: $0) }
            ?? NotchGeometry(
                frameWidth: 1512,
                safeTop: 0,
                leftAuxWidth: nil,
                rightAuxWidth: nil,
                menuBarHeight: 32,
                screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982)
            )
        self.viewModel = NotchViewModel(mediaService: mediaService, geometry: geometry)
    }

    func start() {
        NSApp.setActivationPolicy(.accessory)
        if ProcessInfo.processInfo.environment["NOTCH_DEMO"] == "1" {
            mediaService.setDemo(true)
        }
        if ProcessInfo.processInfo.environment["NOTCH_PIN"] == "1" {
            viewModel.setPinned(true)
        }
        let controller = NotchWindowController(viewModel: viewModel)
        self.windowController = controller
        controller.show()
    }

    func stop() {
        windowController?.tearDown()
        windowController = nil
        mediaService.tearDown()
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            logger.error("Login item: \(error.localizedDescription, privacy: .public)")
        }
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Owned here rather than in SwiftUI `@State`: reading `@State` from `App.init`
    /// builds a second AppState, so everything ran twice and the menu drove the hidden copy.
    let appState = AppState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        appState.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState.stop()
    }
}

struct NotchIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private var appState: AppState { appDelegate.appState }

    var body: some Scene {
        MenuBarExtra("NotchIsland", systemImage: "music.note") {
            Toggle(
                "Preview demo track",
                isOn: Binding(
                    get: { appState.mediaService.isDemoEnabled },
                    set: { appState.mediaService.setDemo($0) }
                )
            )

            Toggle(
                "Pin open",
                isOn: Binding(
                    get: { appState.viewModel.isPinned },
                    set: { appState.viewModel.setPinned($0) }
                )
            )

            Toggle(
                "Launch at login",
                isOn: Binding(
                    get: { appState.launchAtLogin },
                    set: { appState.setLaunchAtLogin($0) }
                )
            )

            if !appState.mediaService.hasMediaKeyPermission {
                Button("Allow Browser Play/Pause…") {
                    appState.mediaService.requestMediaControlPermission()
                }
            }

            if !appState.mediaService.browserSetupNeeded.isEmpty {
                Divider()
                Section("Optional: enable browser scrubber") {
                    ForEach(BrowserKind.allCases.filter { appState.mediaService.browserSetupNeeded.contains($0) }, id: \.self) { kind in
                        if let hint = kind.setupHint {
                            Text(hint)
                        }
                    }
                }
            }

            Divider()

            Button("Quit NotchIsland") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
