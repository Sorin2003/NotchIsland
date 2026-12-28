import Observation
import SwiftUI

enum NotchPresentation: Equatable {
    case idle
    case compact
    case expanded(pinned: Bool)

    var isExpanded: Bool {
        if case .expanded = self { return true }
        return false
    }

    var isPinned: Bool {
        if case .expanded(pinned: true) = self { return true }
        return false
    }

    static func resolve(
        hasMedia: Bool,
        isHovering: Bool,
        isPinned: Bool,
        isShowingSettings: Bool = false
    ) -> NotchPresentation {
        if isPinned {
            return .expanded(pinned: true)
        }
        if isHovering || isShowingSettings {
            return .expanded(pinned: false)
        }
        if hasMedia {
            return .compact
        }
        return .idle
    }
}

@Observable
final class NotchViewModel {
    let mediaService: NowPlayingService
    let loginItem = LoginItem()
    let updater = Updater()
    var geometry: NotchGeometry
    var isHovering = false
    var isPinned = false
    private(set) var isShowingSettings = false
    /// Measured from the popup, whose rows depend on what still needs setting up.
    var settingsHeight: CGFloat = 0
    var reduceMotion = false

    private var hoverTask: Task<Void, Never>?
    private var desiredHover = false

    init(mediaService: NowPlayingService, geometry: NotchGeometry) {
        self.mediaService = mediaService
        self.geometry = geometry
    }

    var presentation: NotchPresentation {
        NotchPresentation.resolve(
            hasMedia: mediaService.track != nil,
            isHovering: isHovering,
            isPinned: isPinned,
            isShowingSettings: isShowingSettings
        )
    }

    var currentSize: CGSize {
        switch presentation {
        case .idle:
            geometry.idleSize
        case .compact:
            geometry.compactSize
        case .expanded:
            geometry.expandedSize
        }
    }

    var topCornerRadius: CGFloat {
        switch presentation {
        case .idle: 6
        case .compact: 8
        case .expanded: NotchGeometry.expandedShoulder
        }
    }

    var bottomCornerRadius: CGFloat {
        switch presentation {
        case .idle: 8
        case .compact: 10
        case .expanded: 28
        }
    }

    func updateHover(inside: Bool) {
        guard inside != desiredHover else { return }
        desiredHover = inside
        hoverTask?.cancel()

        // If already in the requested state, nothing to schedule.
        if inside == isHovering { return }

        let delay: Duration = inside ? .milliseconds(120) : .milliseconds(220)
        hoverTask = Task {
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self.setHovering(inside)
        }
    }

    func setHovering(_ value: Bool) {
        guard value != isHovering else { return }
        let wasExpanded = presentation.isExpanded
        let animation = transitionAnimation(expanding: value || isPinned || isShowingSettings, wasExpanded: wasExpanded)
        withAnimation(animation) {
            isHovering = value
        }
    }

    func setPinned(_ value: Bool) {
        guard value != isPinned else { return }
        let wasExpanded = presentation.isExpanded
        let animation = transitionAnimation(expanding: value || isHovering || isShowingSettings, wasExpanded: wasExpanded)
        withAnimation(animation) {
            isPinned = value
        }
    }

    func setShowingSettings(_ value: Bool) {
        guard value != isShowingSettings else { return }
        if value {
            // Both can change in System Settings while the popup is closed.
            loginItem.refresh()
            mediaService.refreshMediaKeyPermission()
            updater.checkIfStale()
        }
        let wasExpanded = presentation.isExpanded
        let animation = transitionAnimation(expanding: value || isHovering || isPinned, wasExpanded: wasExpanded)
        withAnimation(animation) {
            isShowingSettings = value
        }
    }

    /// A click on the island itself, away from its buttons.
    func handleIslandClick() {
        if isShowingSettings {
            setShowingSettings(false)
        } else {
            setPinned(!isPinned)
        }
    }

    /// Esc or a click elsewhere: closes the settings first, then unpins the island.
    /// Returns false when there was nothing to close.
    func dismiss() -> Bool {
        if isShowingSettings {
            setShowingSettings(false)
        } else if isPinned {
            setPinned(false)
        } else {
            return false
        }
        return true
    }

    /// Animation for the island growing out of, or back into, the notch as media starts and stops.
    /// Expanded, the island keeps its size, so its content swaps without one.
    static func mediaChangeAnimation(hasMedia: Bool, isExpanded: Bool, reduceMotion: Bool) -> Animation? {
        if isExpanded { return nil }
        if reduceMotion { return .easeOut(duration: 0.18) }
        return hasMedia
            ? .spring(response: 0.36, dampingFraction: 0.82)
            : .spring(response: 0.28, dampingFraction: 0.92)
    }

    private func transitionAnimation(expanding: Bool, wasExpanded: Bool) -> Animation {
        if reduceMotion {
            return .easeOut(duration: 0.18)
        }
        if expanding && !wasExpanded {
            return .spring(response: 0.36, dampingFraction: 0.82)
        }
        if !expanding && wasExpanded {
            return .spring(response: 0.28, dampingFraction: 0.92)
        }
        return .spring(response: 0.30, dampingFraction: 0.88)
    }

    func cancelPendingHover() {
        hoverTask?.cancel()
        hoverTask = nil
    }
}
