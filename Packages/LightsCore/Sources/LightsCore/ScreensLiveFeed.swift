import Foundation

/// Screens' push of what's live: its Local API WebSocket, "show" topic, which
/// sends a snapshot the moment the live slide or a media layer changes. The
/// follower waits on it instead of only asking every 0.75 s, so a new slide
/// or a swapped background reaches the SlimPARs as soon as Screens shows it.
/// The old asking stays as a slower backup; if the socket can't connect or
/// drops, the follower asks at its old pace until it's back.
///
/// Its "lighting" topic (Screens 0.45.61 and later) pushes the plan's
/// backgrounds whenever another plan opens, an item moves, or an item's
/// first background changes (here, on another Mac, or by a Shepherd sync):
/// `onPlanChange` runs then, and on every (re)connect, since Screens sends
/// nothing on subscribe. An older Screens just never pushes it.
public actor ScreensLiveFeed {
    /// While connected, how long the follower waits between its own checks
    /// when Screens pushes nothing: a backup in case a push goes missing.
    public static let backupPoll = 2.0
    /// A change pushed this soon after the last one waits this long, so a
    /// burst of pushes (text, overlays) doesn't mean a burst of reads.
    public static let minimumGap = 0.05
    static let reconnectDelay = 3.0
    /// A ping this often; no pong for `deadAfter` means the socket is dead
    /// even if it hasn't said so, and it's opened again.
    static let pingEvery = 10.0
    static let deadAfter = 25.0

    private let url: URL?
    private var runner: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?
    private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    /// A push that came while nobody was waiting: the next wait returns at once.
    private var pending = false
    public private(set) var isConnected = false
    private var planChanged: (@Sendable () -> Void)?
    private var lastHeard = ContinuousClock.now

    /// Runs when Screens' plan backgrounds may have changed.
    public func onPlanChange(_ handler: @escaping @Sendable () -> Void) {
        planChanged = handler
    }

    public init(api: ScreensAPI) {
        url = api.webSocketURL
    }

    public func start() {
        guard runner == nil, let url else { return }
        runner = Task { await self.connectLoop(url) }
    }

    public func stop() {
        runner?.cancel()
        runner = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        isConnected = false
        wakeAll()
    }

    /// Returns when Screens pushes a change, or after `seconds` (longer,
    /// `backupPoll`, while the socket is up). Gives back the seconds waited.
    @discardableResult
    public func wait(upTo seconds: Double) async -> Double {
        let start = ContinuousClock.now
        if pending {
            pending = false
        } else {
            let limit = isConnected ? max(seconds, Self.backupPoll) : seconds
            let id = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    waiters[id] = continuation
                    Task { [weak self] in
                        try? await Task.sleep(for: .seconds(limit))
                        await self?.wake(id)
                    }
                }
            } onCancel: {
                Task { [weak self] in await self?.wake(id) }
            }
        }
        let waited = ContinuousClock.now - start
        return Double(waited.components.seconds) + Double(waited.components.attoseconds) / 1e18
    }

    private func wake(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume()
    }

    private func wakeAll() {
        let all = waiters.values
        waiters.removeAll()
        all.forEach { $0.resume() }
    }

    private func pushed() async {
        if waiters.isEmpty {
            pending = true
        } else {
            try? await Task.sleep(for: .seconds(Self.minimumGap))
            wakeAll()
        }
    }

    private func connectLoop(_ url: URL) async {
        while !Task.isCancelled {
            let socket = URLSession.shared.webSocketTask(with: url)
            self.socket = socket
            socket.resume()
            lastHeard = .now
            let pinger = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(Self.pingEvery))
                    guard let self, !Task.isCancelled else { return }
                    if await !self.stillAlive() { socket.cancel(with: .goingAway, reason: nil); return }
                    try? await socket.send(.string(#"{"type":"ping"}"#))
                }
            }
            do {
                try await socket.send(.string(#"{"type":"subscribe","topics":["show","lighting"]}"#))
                while !Task.isCancelled {
                    guard case .string(let text) = try await socket.receive() else { continue }
                    lastHeard = .now
                    switch Self.kind(of: text) {
                    case .subscribed:
                        isConnected = true
                        // Nothing is pushed on subscribe: look once now.
                        planChanged?()
                        await pushed()
                    case .showChanged:
                        isConnected = true
                        await pushed()
                    case .lightingChanged:
                        planChanged?()
                    case .other: break
                    }
                }
            } catch {}
            pinger.cancel()
            socket.cancel(with: .goingAway, reason: nil)
            if isConnected {
                isConnected = false
                // Something may have changed while the socket was going down.
                wakeAll()
            }
            try? await Task.sleep(for: .seconds(Self.reconnectDelay))
        }
    }

    private func stillAlive() -> Bool {
        ContinuousClock.now - lastHeard < .seconds(Self.deadAfter)
    }

    enum Kind: Equatable { case subscribed, showChanged, lightingChanged, other }

    /// What one WebSocket message from Screens is.
    static func kind(of text: String) -> Kind {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let type = object["type"] as? String
        else { return .other }
        if type == "subscribed", (object["topics"] as? [String])?.contains("show") == true { return .subscribed }
        if type == "event", object["topic"] as? String == "show" { return .showChanged }
        if type == "event", object["topic"] as? String == "lighting" { return .lightingChanged }
        return .other
    }
}

extension ScreensAPI {
    /// ws://host:port/v1/ws?token=KEY: Screens takes the key in the query
    /// for its WebSocket. nil until a host and key are set.
    public var webSocketURL: URL? {
        guard let http = url("/v1/ws"), var parts = URLComponents(url: http, resolvingAgainstBaseURL: false) else { return nil }
        parts.scheme = "ws"
        // Encoded strictly: a "+" in a key must not arrive as a space.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let token = key.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        parts.percentEncodedQuery = "token=\(token)"
        return parts.url
    }
}
