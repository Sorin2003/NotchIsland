import AppKit
import SwiftUI

final class NotchWindowController {
    let viewModel: NotchViewModel
    let panel: NotchPanel

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var localScrollMonitor: Any?
    private var pageSwipe = PageSwipe()
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var isLaptopScreenAvailable = false

    init(viewModel: NotchViewModel) {
        self.viewModel = viewModel

        let panelRect = Self.panelFrame(for: viewModel.geometry)
        self.panel = NotchPanel(contentRect: panelRect)

        let rootView = NotchRootView(viewModel: viewModel)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView

        installMonitors()
        observeScreenChanges()
    }

    func show() {
        updateFrame()
        updatePointerState(mouseLocation: NSEvent.mouseLocation)
    }

    func tearDown() {
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let localScrollMonitor { NSEvent.removeMonitor(localScrollMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        let wsCenter = NSWorkspace.shared.notificationCenter
        if let spaceObserver { wsCenter.removeObserver(spaceObserver) }
        if let wakeObserver { wsCenter.removeObserver(wakeObserver) }
        globalMouseMonitor = nil
        localMouseMonitor = nil
        globalClickMonitor = nil
        localKeyMonitor = nil
        localScrollMonitor = nil
        screenObserver = nil
        spaceObserver = nil
        wakeObserver = nil
        viewModel.cancelPendingHover()
        panel.close()
    }

    private func observeScreenChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateFrame()
            }
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        spaceObserver = wsCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateFrame()
            }
        }

        wakeObserver = wsCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateFrame()
            }
        }
    }

    private func updateFrame() {
        guard let screen = NotchGeometry.laptopScreen() else {
            isLaptopScreenAvailable = false
            panel.ignoresMouseEvents = true
            viewModel.cancelPendingHover()
            viewModel.setHovering(false)
            viewModel.setShowingSettings(false)
            viewModel.setPinned(false)
            panel.orderOut(nil)
            return
        }

        isLaptopScreenAvailable = true
        let newGeometry = NotchGeometry.from(screen: screen)
        viewModel.geometry = newGeometry
        let frame = Self.panelFrame(for: newGeometry)
        panel.setFrame(frame, display: true)
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    private static func panelFrame(for geometry: NotchGeometry) -> NSRect {
        let size = geometry.panelSize
        let x = geometry.screenFrame.midX - size.width / 2
        let y = geometry.screenFrame.maxY - size.height
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func installMonitors() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updatePointerState(mouseLocation: NSEvent.mouseLocation)
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged]
        ) { [weak self] event in
            self?.updatePointerState(mouseLocation: NSEvent.mouseLocation)
            return event
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleOutsideClick(mouseLocation: NSEvent.mouseLocation)
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown]
        ) { [weak self] event in
            guard let self, event.keyCode == 53, self.viewModel.dismiss() else { return event }
            self.updatePointerState(mouseLocation: NSEvent.mouseLocation)
            return nil
        }

        localScrollMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.scrollWheel]
        ) { [weak self] event in
            if let self, event.window === self.panel { self.followSwipe(event) }
            return event
        }
    }

    /// A mouse wheel has no phases, so it only ever scrolls the list of events.
    private func followSwipe(_ event: NSEvent) {
        if event.phase == .began { pageSwipe.begin() }
        guard event.phase == .began || event.phase == .changed, viewModel.presentation.isExpanded,
              let page = pageSwipe.move(x: event.scrollingDeltaX, y: event.scrollingDeltaY)
        else { return }
        viewModel.showPage(page)
    }

    private func activeHitRect() -> CGRect {
        let size = viewModel.currentSize
        // Ensure a minimal hover strip exists even when idle on an external display.
        let hitSize = CGSize(
            width: max(size.width, viewModel.geometry.notchWidth),
            height: max(size.height, max(viewModel.geometry.notchHeight, 24))
        )
        return viewModel.geometry.islandScreenRect(for: hitSize, inflate: 6)
    }

    private func isInside(_ mouseLocation: NSPoint) -> Bool {
        if activeHitRect().contains(mouseLocation) { return true }
        return viewModel.isShowingSettings
            && viewModel.geometry.settingsScreenRect(height: viewModel.settingsHeight, page: viewModel.page).contains(mouseLocation)
    }

    private func updatePointerState(mouseLocation: NSPoint) {
        guard isLaptopScreenAvailable else {
            if !panel.ignoresMouseEvents {
                panel.ignoresMouseEvents = true
            }
            return
        }
        // The panel is larger than what it draws, so clicks beside the island must reach what is below.
        let isOverIsland = isInside(mouseLocation)
        let inside = viewModel.staysOpen(at: mouseLocation, isOverIsland: isOverIsland) || isOverIsland
        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
        }
        viewModel.updateHover(inside: inside)
    }

    private func handleOutsideClick(mouseLocation: NSPoint) {
        guard isLaptopScreenAvailable, !isInside(mouseLocation), viewModel.dismiss() else { return }
        updatePointerState(mouseLocation: mouseLocation)
    }
}
