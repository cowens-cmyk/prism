import AppKit
import LightsCore
import Observation

/// Keeps Prism's window on the rightmost display, where the booth wants it
/// (Screens has the left). macOS can swap the two identical monitors after a
/// restart, and the Desktop it's pinned to swaps with them, so the app checks
/// at launch and whenever the displays change. A window that filled its
/// display fills the new one; otherwise it keeps its size. Settings › General
/// turns it off.
@MainActor
@Observable
final class WindowKeeper {
    static let defaultsKey = "keepOnRightDisplay"

    var isOn: Bool {
        didSet {
            UserDefaults.standard.set(isOn, forKey: Self.defaultsKey)
            if isOn { schedule(after: 0.3) } else { pending?.cancel() }
        }
    }

    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var observer: NSObjectProtocol?

    init() {
        UserDefaults.standard.register(defaults: [Self.defaultsKey: true])
        isOn = UserDefaults.standard.bool(forKey: Self.defaultsKey)
    }

    func start() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // Displays come and go in bursts (wake, a monitor waking late):
            // act once they've settled.
            MainActor.assumeIsolated { self?.schedule(after: 1.5) }
        }
        schedule(after: 0.5)
    }

    private func schedule(after delay: Double) {
        pending?.cancel()
        guard isOn else { return }
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.placeWhenReady()
        }
    }

    /// Waits until the window is up with its full content at a settled size
    /// before moving it: a window moved while it's still being built can be
    /// taken at its loading size (Screens shrank to its loading screen that
    /// way). Gives up after 20 seconds.
    private func placeWhenReady() async {
        var last: NSRect?
        var steady = 0
        for _ in 0..<80 {
            if Task.isCancelled { return }
            if let window = Self.mainWindow(), Self.isReady(window) {
                if window.frame == last { steady += 1 } else { steady = 0; last = window.frame }
                if steady >= 2 { place(window); return }
            } else {
                steady = 0
                last = nil
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func place(_ window: NSWindow) {
        // A full-screen window has its own Space; macOS moves that with the
        // display, and a frame set on it is ignored.
        guard isOn, !window.styleMask.contains(.fullScreen), !window.isMiniaturized else { return }
        let displays = NSScreen.screens.map { WindowPlacement.Display(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        guard let target = WindowPlacement.target(for: window.frame, displays: displays) else { return }
        window.setFrame(target, display: true, animate: false)
    }

    private static func isReady(_ window: NSWindow) -> Bool {
        guard window.isVisible, !window.inLiveResize, let content = window.contentView,
              !content.subviews.isEmpty else { return false }
        // The content's minimum size (ContentView: 900×600): anything smaller
        // is a window still being laid out.
        let size = window.contentLayoutRect.size
        return size.width >= 900 && size.height >= 600
    }

    /// The cue window (Window id "main"), not Settings or a sheet.
    static func mainWindow() -> NSWindow? {
        let windows = NSApp.windows.filter { $0.styleMask.contains(.titled) && !($0 is NSPanel) && $0.sheetParent == nil }
        return windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }
            ?? windows.filter { $0.title == "Prism" }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
}
