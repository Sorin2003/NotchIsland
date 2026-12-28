import AppKit
import CoreGraphics

struct NotchGeometry: Equatable {
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let hasHardwareNotch: Bool
    let screenFrame: CGRect

    static let fallbackNotchWidth: CGFloat = 190
    static let fallbackMenuBarHeight: CGFloat = 32
    static let compactEarWidth: CGFloat = 38
    static let compactShoulderInset: CGFloat = 10
    static let expandedExtraWidth: CGFloat = 148
    static let expandedMinWidth: CGFloat = 408
    static let expandedBodyHeight: CGFloat = 136
    static let calendarBodyHeight: CGFloat = 186
    /// How far the shoulders of the open island flare past its straight sides.
    static let expandedShoulder: CGFloat = 12
    static let settingsWidth: CGFloat = 300
    static let settingsGap: CGFloat = 8
    /// Room kept below the island for the settings popup at its tallest.
    static let settingsMaxHeight: CGFloat = 560

    init(
        frameWidth: CGFloat,
        safeTop: CGFloat,
        leftAuxWidth: CGFloat?,
        rightAuxWidth: CGFloat?,
        menuBarHeight: CGFloat,
        screenFrame: CGRect = .zero
    ) {
        self.screenFrame = screenFrame
        if safeTop > 0, let leftWidth = leftAuxWidth, let rightWidth = rightAuxWidth {
            let computed = frameWidth - leftWidth - rightWidth
            self.notchWidth = computed > 0 ? computed : Self.fallbackNotchWidth
            self.notchHeight = safeTop
            self.hasHardwareNotch = true
        } else {
            self.notchWidth = Self.fallbackNotchWidth
            self.notchHeight = menuBarHeight > 0 ? menuBarHeight : Self.fallbackMenuBarHeight
            self.hasHardwareNotch = false
        }
    }

    static func from(screen: NSScreen) -> NotchGeometry {
        let frame = screen.frame
        let safeTop = screen.safeAreaInsets.top
        let leftWidth = screen.auxiliaryTopLeftArea?.width
        let rightWidth = screen.auxiliaryTopRightArea?.width
        let menuBarHeight = frame.maxY - screen.visibleFrame.maxY

        return NotchGeometry(
            frameWidth: frame.width,
            safeTop: safeTop,
            leftAuxWidth: leftWidth,
            rightAuxWidth: rightWidth,
            menuBarHeight: menuBarHeight,
            screenFrame: frame
        )
    }

    struct ScreenCandidate: Equatable, Sendable {
        let index: Int
        let isBuiltIn: Bool
        let safeAreaTop: CGFloat
    }

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static func isBuiltInScreen(_ screen: NSScreen) -> Bool {
        guard let id = displayID(of: screen) else { return false }
        return CGDisplayIsBuiltin(id) != 0
    }

    static func selectLaptopScreenIndex(from candidates: [ScreenCandidate]) -> Int? {
        if let builtIn = candidates.first(where: { $0.isBuiltIn }) {
            return builtIn.index
        }
        if let notched = candidates.first(where: { $0.safeAreaTop > 0 }) {
            return notched.index
        }
        return nil
    }

    static func laptopScreen() -> NSScreen? {
        let screens = NSScreen.screens
        let candidates = screens.enumerated().map { index, screen in
            ScreenCandidate(
                index: index,
                isBuiltIn: isBuiltInScreen(screen),
                safeAreaTop: screen.safeAreaInsets.top
            )
        }
        guard let selectedIndex = selectLaptopScreenIndex(from: candidates) else {
            return nil
        }
        return screens[selectedIndex]
    }

    var idleSize: CGSize {
        hasHardwareNotch
            ? CGSize(width: notchWidth, height: notchHeight)
            : CGSize(width: 0, height: 0)
    }

    var compactSize: CGSize {
        CGSize(width: notchWidth + (Self.compactEarWidth + Self.compactShoulderInset) * 2, height: notchHeight)
    }

    var expandedSize: CGSize {
        CGSize(
            width: max(notchWidth + Self.expandedExtraWidth, Self.expandedMinWidth),
            height: notchHeight + Self.expandedBodyHeight
        )
    }

    func expandedSize(for page: NotchPage) -> CGSize {
        switch page {
        case .nowPlaying: expandedSize
        case .calendar: CGSize(width: expandedSize.width, height: notchHeight + Self.calendarBodyHeight)
        }
    }

    var panelSize: CGSize {
        let tallest = max(expandedSize(for: .nowPlaying).height, expandedSize(for: .calendar).height)
        return CGSize(
            width: expandedSize.width + 48,
            height: tallest + Self.settingsGap + Self.settingsMaxHeight + 48
        )
    }

    /// The settings popup hangs below the open island, lined up with its right side.
    func settingsScreenRect(height: CGFloat, page: NotchPage = .nowPlaying) -> CGRect {
        let island = islandScreenRect(for: expandedSize(for: page))
        return CGRect(
            x: island.maxX - Self.expandedShoulder - Self.settingsWidth,
            y: island.minY - Self.settingsGap - height,
            width: Self.settingsWidth,
            height: height
        )
    }

    func islandScreenRect(for size: CGSize, inflate: CGFloat = 0) -> CGRect {
        let width = size.width + inflate * 2
        let height = size.height + inflate
        let x = screenFrame.midX - width / 2
        let y = screenFrame.maxY - height
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
