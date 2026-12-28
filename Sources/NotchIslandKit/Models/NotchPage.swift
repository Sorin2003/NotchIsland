import CoreGraphics

/// What the open island shows. The calendar is to the right of the player.
nonisolated enum NotchPage: Equatable, Sendable {
    case nowPlaying, calendar
}

/// Turns a two-finger sideways swipe into one page change.
nonisolated struct PageSwipe {
    static let distance: CGFloat = 40

    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var isFinished = true

    mutating func begin() {
        x = 0
        y = 0
        isFinished = false
    }

    /// The page to show once the swipe is long enough, and only once for each swipe.
    /// Content follows the fingers, so moving it to the left brings in the page on the right.
    mutating func move(x deltaX: CGFloat, y deltaY: CGFloat) -> NotchPage? {
        guard !isFinished else { return nil }
        x += deltaX
        y += deltaY
        guard abs(x) >= Self.distance else { return nil }
        isFinished = true
        guard abs(x) > abs(y) * 2 else { return nil }
        return x < 0 ? .calendar : .nowPlaying
    }
}
