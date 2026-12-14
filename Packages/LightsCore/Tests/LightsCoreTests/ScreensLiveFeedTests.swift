import Foundation
import Network
import Testing
@testable import LightsCore

/// A stand-in for Screens' WebSocket on 127.0.0.1: answers the subscribe
/// and pushes a "show" event when asked.
private final class FakeScreensSocket: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "fake-screens")
    private var connection: NWConnection?
    private(set) var subscribeText: String?
    var port: Int { Int(listener.port?.rawValue ?? 0) }

    init() throws {
        let parameters = NWParameters.tcp
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        parameters.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            self.connection = connection
            connection.start(queue: self.queue)
            self.receive(connection)
        }
    }

    func start() async throws {
        let ready = AsyncStream<Void>.makeStream()
        listener.stateUpdateHandler = { if case .ready = $0 { ready.continuation.yield() } }
        listener.start(queue: queue)
        for await _ in ready.stream { break }
    }

    private func receive(_ connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, error == nil else { return }
            if let data, let text = String(data: data, encoding: .utf8), text.contains("subscribe") {
                self.subscribeText = text
                self.send(#"{"type":"subscribed","topics":["show"]}"#)
            }
            self.receive(connection)
        }
    }

    func send(_ text: String) {
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "text", metadata: [metadata])
        connection?.send(content: Data(text.utf8), contentContext: context, isComplete: true, completion: .idempotent)
    }

    func stop() { listener.cancel(); connection?.cancel() }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}

struct ScreensLiveFeedTests {
    @Test func readsScreensMessages() {
        #expect(ScreensLiveFeed.kind(of: #"{"type":"event","topic":"show","data":{}}"#) == .showChanged)
        #expect(ScreensLiveFeed.kind(of: #"{"type":"event","topic":"timers","data":[]}"#) == .other)
        #expect(ScreensLiveFeed.kind(of: #"{"type":"subscribed","topics":["show"]}"#) == .subscribed)
        #expect(ScreensLiveFeed.kind(of: #"{"type":"event","topic":"lighting","data":{"positions":[]}}"#) == .lightingChanged)
        #expect(ScreensLiveFeed.kind(of: #"{"type":"pong"}"#) == .other)
        #expect(ScreensLiveFeed.kind(of: "not json") == .other)
    }

    @Test func socketAddressCarriesTheKey() {
        let api = ScreensAPI(host: "127.0.0.1", port: 6980, key: "a+b/c")
        #expect(api.webSocketURL?.absoluteString == "ws://127.0.0.1:6980/v1/ws?token=a%2Bb%2Fc")
        #expect(ScreensAPI(host: "", port: 6980, key: "k").webSocketURL == nil)
    }

    @Test func aPushEndsTheWaitAtOnce() async throws {
        let server = try FakeScreensSocket()
        try await server.start()
        defer { server.stop() }
        let feed = ScreensLiveFeed(api: ScreensAPI(host: "127.0.0.1", port: server.port, key: "k"))
        let planChecks = Counter()
        await feed.onPlanChange { planChecks.add() }
        await feed.start()
        // Connected once Screens answers the subscribe.
        for _ in 0..<100 where await !feed.isConnected { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await feed.isConnected)
        #expect(server.subscribeText?.contains(#""show""#) == true)
        #expect(server.subscribeText?.contains(#""lighting""#) == true)
        // Connecting looks at the plan once; a lighting push looks again.
        #expect(planChecks.value == 1)
        server.send(#"{"type":"event","topic":"lighting","data":{"positions":[]}}"#)
        for _ in 0..<50 where planChecks.value < 2 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(planChecks.value == 2)
        _ = await feed.wait(upTo: 0.01) // the connect's own wake-up

        Task {
            try? await Task.sleep(for: .milliseconds(200))
            server.send(#"{"type":"event","topic":"show","data":{}}"#)
        }
        let waited = await feed.wait(upTo: 5)
        #expect(waited < 1.5)

        // A push while nobody waits isn't lost: the next wait returns at once.
        server.send(#"{"type":"event","topic":"show","data":{}}"#)
        try await Task.sleep(for: .milliseconds(200))
        #expect(await feed.wait(upTo: 5) < 0.5)

        // Connected and quiet: waits the backup time, not the 0.75 s asked.
        let quiet = await feed.wait(upTo: 0.75)
        #expect(quiet >= ScreensLiveFeed.backupPoll - 0.1)
        await feed.stop()
    }

    @Test func withoutScreensItWaitsTheTimeAsked() async {
        // Nothing listens on port 9: the feed never connects.
        let feed = ScreensLiveFeed(api: ScreensAPI(host: "127.0.0.1", port: 9, key: "k"))
        await feed.start()
        let waited = await feed.wait(upTo: 0.3)
        #expect(waited >= 0.25 && waited < 1)
        await feed.stop()
    }
}
