import CoreGraphics

/// Where Prism's window goes so it sits on the rightmost display. The booth
/// Mac has two identical monitors that macOS can swap after a restart;
/// Screens takes the left one and Prism the right. Pure geometry, in AppKit's
/// global coordinates (y up), so it can be tested without displays.
public enum WindowPlacement {
    public struct Display: Equatable, Sendable {
        /// The whole display (NSScreen.frame).
        public var frame: CGRect
        /// Without the menu bar and Dock (NSScreen.visibleFrame).
        public var visibleFrame: CGRect

        public init(frame: CGRect, visibleFrame: CGRect) {
            self.frame = frame
            self.visibleFrame = visibleFrame
        }
    }

    /// A window covering this much of its display's visible area counts as
    /// filling it. macOS's own Fill tiling leaves a margin (the booth's
    /// tiled window is 30 pt short of the top), so an exact match is too strict.
    public static let fillShare: CGFloat = 0.9

    /// The display furthest right (by its left edge; the higher one on a tie,
    /// for displays stacked in a column, then the wider one).
    public static func rightmost(_ displays: [Display]) -> Display? {
        displays.max { a, b in
            if a.frame.minX != b.frame.minX { return a.frame.minX < b.frame.minX }
            if a.frame.maxY != b.frame.maxY { return a.frame.maxY < b.frame.maxY }
            return a.frame.width < b.frame.width
        }
    }

    /// The display holding most of the window, or the nearest one when it's
    /// off every display.
    public static func display(of window: CGRect, in displays: [Display]) -> Display? {
        let overlapping = displays
            .map { ($0, $0.frame.intersection(window)) }
            .filter { !$0.1.isNull && $0.1.width > 0 && $0.1.height > 0 }
        if let best = overlapping.max(by: { $0.1.width * $0.1.height < $1.1.width * $1.1.height }) {
            return best.0
        }
        let center = CGPoint(x: window.midX, y: window.midY)
        return displays.min { distance(center, $0.frame) < distance(center, $1.frame) }
    }

    /// Whether the window fills the display's visible area (zoomed or
    /// dragged to the edges).
    public static func fills(_ window: CGRect, _ display: Display) -> Bool {
        let v = display.visibleFrame
        let covered = v.intersection(window)
        guard !covered.isNull, v.width > 0, v.height > 0 else { return false }
        return covered.width * covered.height >= fillShare * v.width * v.height
    }

    /// The frame that puts the window on the rightmost display, or nil when
    /// it's already there (or there's no display). A window that filled its
    /// display fills the new one; otherwise it keeps its size (shrunk only to
    /// fit) and its place relative to the display's top-left corner.
    public static func target(for window: CGRect, displays: [Display]) -> CGRect? {
        guard let right = rightmost(displays) else { return nil }
        let current = display(of: window, in: displays)
        if current == right, right.frame.contains(CGPoint(x: window.midX, y: window.midY)) { return nil }
        let v = right.visibleFrame
        if let current, fills(window, current) { return v.integral }
        let width = min(window.width, v.width), height = min(window.height, v.height)
        // Offset from the old display's visible top-left; centred when the
        // window was off every display.
        var x = v.midX - width / 2, y = v.midY - height / 2
        if let current {
            x = v.minX + (window.minX - current.visibleFrame.minX)
            y = v.maxY - (current.visibleFrame.maxY - window.maxY) - height
        }
        x = min(max(x, v.minX), v.maxX - width)
        y = min(max(y, v.minY), v.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height).integral
    }

    private static func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }
}
