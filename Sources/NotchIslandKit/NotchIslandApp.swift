import AppKit

/// The app has no Dock icon, menu bar icon or ordinary window: the island is its whole interface.
/// macOS quits a menu bar app when its icon is removed, so there is deliberately no icon to remove.
public enum NotchIslandMain {
    /// `NSApplication` does not keep its delegate alive.
    private static let delegate = AppDelegate()

    public static func run() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var viewModel: NotchViewModel?
    private var windowController: NotchWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let geometry = NotchGeometry.laptopScreen().map { NotchGeometry.from(screen: $0) }
            ?? NotchGeometry(
                frameWidth: 1512,
                safeTop: 0,
                leftAuxWidth: nil,
                rightAuxWidth: nil,
                menuBarHeight: 32,
                screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982)
            )
        let viewModel = NotchViewModel(mediaService: NowPlayingService(), geometry: geometry)
        self.viewModel = viewModel

        let environment = ProcessInfo.processInfo.environment
        if environment["NOTCH_DEMO"] == "1" {
            viewModel.mediaService.setDemo(true)
        }
        if environment["NOTCH_PIN"] == "1" {
            viewModel.setPinned(true)
        }

        let controller = NotchWindowController(viewModel: viewModel)
        windowController = controller
        controller.show()
        viewModel.mediaService.start()
        viewModel.calendar.start()
        viewModel.updater.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        windowController?.tearDown()
        windowController = nil
        viewModel?.updater.stop()
        viewModel?.calendar.stop()
        viewModel?.mediaService.tearDown()
    }
}
